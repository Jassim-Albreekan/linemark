# The AI on the phone, questions in other languages

31 December 2026, with `eval/languages_test.dart` on a computer: the search, the prompt and the two AI files of the app. The documents
are in Arabic and English. No question here was used to choose the wording, and each was asked once.

| | |
|---|---|
| Answered in the language of the question | 23 of 23 |
| Right passage was found | 18 of 19 |
| The answer cites the right passage | 18 of 19 |
| Questions without an answer that were refused | 4 of 4 |

Version 1.0.0 told the AI to answer every question with Latin letters in English. On the 19 questions for tuning, 2 answers were in the
right language. Now it is 18 of 19: one refusal came in English for a question in Urdu.

`indonesian-1` is wrong: the search took the price for extra hours of a machine for the pay for extra hours of work.

The 60 questions in Arabic and English were asked again with the new version. Of the 40 for tuning, 33 of 33 were found, 32 cited, and
7 of 7 refused. Of the 20 kept aside, 16 of 17 were found and cited, and 3 of 3 refused, as before. In `ar-09` the search misses the
passage. This time the AI did not say so, but gave the allowance for business trips as the answer, which is wrong. `en-10` is wrong too: it took the days of a delivery for the hours of a
technician.

The name of the language was right for all 102 questions, and for 22 more that are short or mix two scripts.

Claude Code wrote the questions and judged the languages. No native speaker has read them.

| Question | Answer | Expected |
|---|---|---|
| `french-4` À quelle hauteur le chariot élévateur électrique peut-il lever ? | Le chariot élévateur électrique FL-180E peut soulever jusqu'à 1,800 kg à une hauteur de 5,5 mètres [1]. | 5.5 metres |
| `french-5` Quelle prime ai-je si je recommande un ami et qu'il est embauché ? | Vous recevrez une prime de 1,500 riyals après la période d'essai si vous recommandez quelqu'un qui est embauché [1]. | 1,500 ريال بعد فترة التجربة |
| `spanish-3` ¿Puedo alquilar la grúa sin operador? | Solo se puede alquilar una grúa con nuestro propio operador [1]. | No, only with our own operator |
| `spanish-4` ¿Cuánto cuesta alquilar el generador GN-80 al mes? | El precio mensual del generador GN-80 es de 10,800 riales [1]. | 10,800 ريال |
| `german-3` Ab welcher Höhe brauche ich einen Sicherheitsgurt? | Ein Sicherheitsgurt ist über 1,8 Metern erforderlich [1]. | Above 1.8 metres |
| `german-4` Wie viele Jahre bewahrt die Firma die Wartungsunterlagen auf? | Die Aufzeichnungen der Wartung werden für fünf Jahre aufbewahrt [1]. | خمس سنوات |
| `turkish-4` Kiralanan bir makinenin konumu ne kadar süre saklanır? | Kiralanan makinelerin konumu 90 gün boyunca saklanır ve yalnızca hırsızlık, bakım ve toplama için kullanılır [1]. | 90 days |
| `turkish-5` Sertifikalı forklift operatörü kursu ne kadar? | Müşteri sorularına göre sertifikalı forklift operatör kursunun süresi üç gündür ve maliyeti kişi başı 900 Riyal'dir [1]. | 900 ريال للشخص |
| `urdu-4` غلط پاس ورڈ کے بعد میرا اکاؤنٹ بند ہو گیا ہے۔ یہ کتنی دیر بند رہے گا؟ | اگر پانچ غلط کوششوں کے بعد آپ کا اکاؤنٹ ایک گھنٹے کے لیے لاک ہو جائے گا [1]. | One hour |
| `hindi-3` बिल देर से चुकाने पर कितना जुर्माना लगता है? | देर से भुगतान करने पर प्रति माह 2% का विलंब शुल्क जोड़ा जाता है [1]। यदि 60 दिनों तक भुगतान नहीं किया जाता है, तो कंपनी मशीन ले सकती है [2]। | 2% في الشهر |
| `chinese-3` 加班时间按什么标准付工资？ | 加班每小时支付基本时薪的150% [1]。加班工资以次月工资支付 [2]。 | 150% of the basic hourly wage |
| `russian-3` Какую максимальную нагрузку выдерживает платформа SL-12? | Платформа SL-12 выдерживает 320 кг, что составляет двух человек с инструментами [1]. | 320 كجم |
| `persian-1` سه روز به خاطر بیماری غایب بودم. چه مدرکی لازم است و تا کی باید تحویل بدهم؟ | برای مرخصی پزشکی، شما باید قبل از ساعت ۹ صبح در همان روز به مدیر خود اطلاع دهید [1]. اگر مرخصی پزشکی بیش از دو روز باشد، باید ظرف سه روز یک گزارش پزشکی ارائه دهید [2]. | تقرير طبي خلال ثلاثة أيام |
| `persian-2` حداکثر چقدر برای خسارت اتفاقی باید بپردازم؟ | برای خسارت تصادفی، مشتری حداکثر ۵۰۰۰ ریال به ازای هر رویداد پرداخت می‌کند، اگر حادثه ظرف ۲۴ ساعت گزارش شده باشد [1]. | 5,000 SAR per event |
| `portuguese-1` Qual é o depósito para um cliente novo? | O cliente novo paga um seguro igual ao valor de sete dias [1]. | Seven days of rent |
| `italian-1` Fino a che altezza può sollevare il carrello elevatore elettrico? | Il carrello elevatore elettrico FL-180E solleva fino a una quota di 5.5 metri [1]. | 5.5 metres |
| `indonesian-1` Berapa bayaran untuk jam lembur? | Biaya untuk setiap jam operasi tambahan adalah sepersepuluh dari harga harian [1]. | 150% of the basic hourly wage |
| `japanese-1` 安全帯は何メートル以上の高さで必要ですか？ | ハーネスは1.8メートル以上の高さで必要です [1]. | Above 1.8 metres |
| `korean-1` 임대한 기계의 위치 정보는 얼마나 오래 보관되나요? | 임대한 기계의 위치 정보는 도난, 유지보수 및 수거 목적으로 90일 동안 저장됩니다 [1]. | 90 days |
| `french-6` Combien coûte la location d'un camion toupie à béton ? | Les documents ne couvrent pas le coût de la location d'un camion toupie à béton. | refusal |
| `spanish-5` ¿Cuántos días de permiso para exámenes tiene un empleado que estudia en la universidad? | Los documentos no cubren cuántos días de permiso para exámenes tiene un empleado que estudia en la universidad. | refusal |
| `german-5` Wie schwer dürfen die Baggerzähne der EX-210 höchstens sein? | Die Dokumente geben nicht an, wie schwer die Baggerzähne der EX-210 höchstens sein dürfen. | refusal |
| `persian-3` قیمت اجاره کامیون میکسر بتن چقدر است؟ | مستندات ارائه شده شامل لیست قیمت تجهیزات مختلف مانند جرثقیل، مولد برق و حفاری است اما قیمت اجاره کامیون میکسر بتن ذکر نشده است. | refusal |
