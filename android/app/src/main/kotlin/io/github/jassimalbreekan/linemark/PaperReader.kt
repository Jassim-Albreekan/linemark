package io.github.jassimalbreekan.linemark

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.googlecode.tesseract.android.TessBaseAPI
import com.googlecode.tesseract.android.TessBaseAPI.PageIteratorLevel
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Reads the text of a photo with Tesseract. The other side is lib/Providers/paper_reader.dart. */
class PaperReader(private val context: Context, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "linemark/paper").also { it.setMethodCallHandler(this) }
    private val screen = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    /** The page that is being read now. */
    private var reading: TessBaseAPI? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "read" -> {
                val gray = call.argument<ByteArray>("gray")!!
                val width = call.argument<Int>("width")!!
                val height = call.argument<Int>("height")!!
                val columns = call.argument<Boolean>("columns")!!
                worker.execute {
                    // An Error too: a phone without room for the models, or a library that does not load.
                    val answer = runCatching { read(gray, width, height, columns) }
                    screen.post {
                        answer.fold(result::success) { result.error("not_read", it.javaClass.simpleName, null) }
                    }
                }
            }
            "canScan" -> result.success(
                runCatching { context.packageManager.getPackageInfo("com.google.android.gms", 0) }.isSuccess,
            )
            "stop" -> {
                synchronized(this) { reading?.stop() }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * One list for each row: whether it starts a paragraph, then its words with how sure they are and their place.
     * A number on a page with Arabic text comes with a second reading and how sure that one is.
     */
    private fun read(gray: ByteArray, width: Int, height: Int, columns: Boolean): List<List<Any>> {
        val api = TessBaseAPI { values ->
            screen.post { channel.invokeMethod("progress", values.percent) }
        }
        try {
            check(api.init(models().path, "ara+eng", TessBaseAPI.OEM_LSTM_ONLY)) { "models" }
            // Not always AUTO: that reads a table column by column, and the price loses its row.
            api.pageSegMode =
                if (columns) TessBaseAPI.PageSegMode.PSM_AUTO else TessBaseAPI.PageSegMode.PSM_SINGLE_COLUMN
            api.setVariable("user_defined_dpi", "200")
            api.setImage(gray, width, height, 1, width)
            synchronized(this) { reading = api }
            api.getHOCRText(0) // only this one reports its progress and can be stopped
            val rows = mutableListOf<MutableList<Any>>()
            val words = api.resultIterator ?: return rows
            words.begin()
            do {
                val text = words.getUTF8Text(PageIteratorLevel.RIL_WORD) ?: continue
                if (rows.isEmpty() || words.isAtBeginningOf(PageIteratorLevel.RIL_TEXTLINE)) {
                    rows.add(mutableListOf(words.isAtBeginningOf(PageIteratorLevel.RIL_PARA)))
                }
                val box = words.getBoundingRect(PageIteratorLevel.RIL_WORD)
                val sure = words.confidence(PageIteratorLevel.RIL_WORD).toDouble()
                rows.last().add(listOf(text, sure, box.left, box.top, box.right, box.bottom))
            } while (words.next(PageIteratorLevel.RIL_WORD))
            words.delete()
            readNumbersAgain(rows, gray, width, height)
            return rows
        } finally {
            synchronized(this) { reading = null }
            api.recycle()
        }
    }

    /** Between Arabic words the reader loses digits: 7,900 becomes 0. The English model alone, on that place, does not. */
    private fun readNumbersAgain(rows: List<MutableList<Any>>, gray: ByteArray, width: Int, height: Int) {
        val words = rows.flatMap { row -> (1 until row.size).map { row to it } }
        fun text(at: Pair<MutableList<Any>, Int>) = (at.first[at.second] as List<*>)[0] as String
        if (words.none { at -> text(at).any { it in '\u0620'..'\u064A' } }) return
        val numbers = words.filter { at -> text(at).any { it in '0'..'9' } }
        if (numbers.isEmpty()) return
        val api = TessBaseAPI()
        try {
            check(api.init(models().path, "eng", TessBaseAPI.OEM_LSTM_ONLY)) { "models" }
            api.pageSegMode = TessBaseAPI.PageSegMode.PSM_SINGLE_WORD
            api.setVariable("user_defined_dpi", "200")
            api.setImage(gray, width, height, 1, width)
            for ((row, i) in numbers) {
                val word = row[i] as List<*>
                val (left, top, right, bottom) = word.subList(2, 6).map { it as Int }
                val (from, to) = wholeNumber(gray, width, left, top, right, bottom)
                val x = maxOf(0, from - 6)
                val y = maxOf(0, top - 6)
                api.setRectangle(x, y, minOf(width, to + 6) - x, minOf(height, bottom + 6) - y)
                row[i] = word.map { it!! } + listOf(api.getUTF8Text().trim(), api.meanConfidence().toDouble())
            }
        } finally {
            api.recycle()
        }
    }

    /** The box often holds only some of the digits. This goes on to both sides until the next wide gap. */
    private fun wholeNumber(gray: ByteArray, width: Int, left: Int, top: Int, right: Int, bottom: Int): Pair<Int, Int> {
        val gap = maxOf(2, (bottom - top) / 4)
        fun ink(x: Int) = (top until bottom).any { y -> (gray[y * width + x].toInt() and 0xFF) < 128 }
        var from = left
        var to = right
        while (true) from = (maxOf(0, from - gap) until from).firstOrNull(::ink) ?: break
        while (true) to = (to until minOf(width, to + gap)).lastOrNull(::ink)?.plus(1) ?: break
        return from to to
    }

    /** Tesseract needs its models as files. */
    private fun models(): File {
        val folder = File(context.noBackupFilesDir, "paper")
        val data = File(folder, "tessdata").apply { mkdirs() }
        for (name in listOf("ara", "eng")) {
            val file = File(data, "$name.traineddata")
            if (file.exists()) continue
            val part = File(data, "$name.part")
            context.assets.open("tessdata/$name.traineddata").use { from -> part.outputStream().use(from::copyTo) }
            check(part.renameTo(file)) { "models" }
        }
        return folder
    }

    fun close() {
        channel.setMethodCallHandler(null)
        synchronized(this) { reading?.stop() }
        worker.shutdown()
    }
}
