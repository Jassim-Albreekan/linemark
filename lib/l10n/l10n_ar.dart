// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'l10n.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class L10nAr extends L10n {
  L10nAr([String locale = 'ar']) : super(locale);

  @override
  String get newChat => 'محادثة جديدة';

  @override
  String get chats => 'المحادثات';

  @override
  String get noChats => 'لا توجد محادثات بعد';

  @override
  String get chatOptions => 'خيارات المحادثة';

  @override
  String get rename => 'إعادة تسمية';

  @override
  String get renameChat => 'إعادة تسمية المحادثة';

  @override
  String get title => 'العنوان';

  @override
  String get save => 'حفظ';

  @override
  String get cancel => 'إلغاء';

  @override
  String get delete => 'حذف';

  @override
  String get deleteChat => 'هل تريد حذف هذه المحادثة؟';

  @override
  String get deleteChatText => 'ستُحذف رسائلها نهائيًا، وتبقى مستنداتك.';

  @override
  String get signOut => 'تسجيل الخروج';

  @override
  String get accountOptions => 'خيارات الحساب';

  @override
  String get privacy => 'الخصوصية';

  @override
  String get deleteAccount => 'حذف حسابي';

  @override
  String get deleteAccountAsk => 'هل تريد حذف حسابك؟';

  @override
  String get deleteAccountText => 'سيُحذف حسابك ومحادثاتك ومستنداتك نهائيًا، من هذا الهاتف ومن السحابة.';

  @override
  String get deletingAccount => 'جارٍ حذف حسابك...';

  @override
  String get documents => 'المستندات';

  @override
  String get now => 'الآن';

  @override
  String get yesterday => 'أمس';

  @override
  String get chatsNotLoaded => 'تعذّر تحميل محادثاتك.';

  @override
  String get chatNotLoaded => 'تعذّر تحميل هذه المحادثة.';

  @override
  String get documentsNotLoaded => 'تعذّر تحميل مستنداتك.';

  @override
  String get notSaved => 'تعذّر حفظ آخر تغيير.';

  @override
  String get pageNotOpened => 'تعذّر فتح هذه الصفحة.';

  @override
  String get tryAgain => 'حاول مرة أخرى';

  @override
  String get didNotWork => 'لم ينجح ذلك. حاول مرة أخرى.';

  @override
  String get wentWrong => 'حدث خطأ ما. حاول مرة أخرى.';

  @override
  String get noAnswerYet => 'لا توجد إجابة بعد.';

  @override
  String get answerFailed => 'لم تكتمل هذه الإجابة. حاول مرة أخرى.';

  @override
  String get stopped => 'توقفت الإجابة';

  @override
  String get writing => 'جارٍ كتابة الإجابة';

  @override
  String get copy => 'نسخ';

  @override
  String get copied => 'تم النسخ';

  @override
  String get readAloud => 'قراءة بصوت عالٍ';

  @override
  String get stopReading => 'إيقاف القراءة';

  @override
  String get webPage => 'صفحة ويب';

  @override
  String get askAnything => 'اسأل أي شيء';

  @override
  String get listening => 'أستمع إليك...';

  @override
  String get speak => 'تحدث';

  @override
  String get stopListening => 'إيقاف الاستماع';

  @override
  String get send => 'إرسال';

  @override
  String get stopAnswer => 'إيقاف الإجابة';

  @override
  String get noMicrophone => 'الميكروفون غير متاح. تحقق من الإذن في الإعدادات.';

  @override
  String get whatToFind => 'عمّ تبحث اليوم؟';

  @override
  String get emptyNoDocuments => 'أضف ملف PDF أو Word أو ملفًا نصيًا، بالعربية أو الإنجليزية، ثم اسأل عنه.';

  @override
  String get emptyWithDocuments => 'عندما تأتي الإجابة من مستند، ترى السطر نفسه.';

  @override
  String get addDocument => 'إضافة مستند';

  @override
  String get chooseDocuments => 'اختيار المستندات';

  @override
  String get allDocuments => 'كل المستندات';

  @override
  String get moreChoices => 'المزيد';

  @override
  String get documentsForChat => 'مستندات هذه المحادثة';

  @override
  String get uploadDocument => 'رفع مستند';

  @override
  String get fileKinds => 'PDF أو Word أو نص';

  @override
  String get useDocuments => 'استخدام هذه المستندات';

  @override
  String get noDocuments => 'لا توجد مستندات بعد.';

  @override
  String get noDocumentsHint => 'أضف ملف PDF أو Word أو ملفًا نصيًا، بالعربية أو الإنجليزية، واسأل عنه.';

  @override
  String get reading => 'جارٍ القراءة...';

  @override
  String get deleteDocument => 'هل تريد حذف هذا المستند؟';

  @override
  String get ready => 'جاهز';

  @override
  String get fileNotRead => 'تعذّرت قراءة هذا الملف.';

  @override
  String get waiting => 'في الانتظار...';

  @override
  String get documentDeletedQuote => 'حُذف هذا المستند. بقي الجزء المقتبس فقط.';

  @override
  String get passageNotLoaded => 'تعذّر تحميل المقطع كاملًا.';

  @override
  String get aiFreeReason => 'يعمل الذكاء الاصطناعي المجاني على هذا الهاتف، حتى بدون إنترنت.';

  @override
  String get aiSearchReason => 'للبحث في مستنداتك، يحتاج هذا الهاتف إلى ذكاء اصطناعي صغير.';

  @override
  String get aiReadReason => 'لقراءة المستندات، يحتاج هذا الهاتف إلى ذكاء اصطناعي صغير.';

  @override
  String get aiReady => 'الذكاء الاصطناعي جاهز';

  @override
  String get download => 'تنزيل';

  @override
  String get checkingDownload => 'جارٍ التحقق من التنزيل...';

  @override
  String get keepOpen => 'أبقِ التطبيق مفتوحًا. إذا توقف التنزيل، يُكمل من الموضع نفسه.';

  @override
  String get aiModel => 'نموذج الذكاء الاصطناعي';

  @override
  String get chooseModel => 'اختيار نموذج الذكاء الاصطناعي';

  @override
  String get chosen => 'مختار';

  @override
  String get free => 'مجاني';

  @override
  String get paid => 'مدفوع';

  @override
  String get checkEmail => 'تحقق من بريدك';

  @override
  String get yourEmail => 'بريدك';

  @override
  String get otherAccount => 'استخدام حساب آخر';

  @override
  String get sendEmailAgain => 'إرسال الرسالة مرة أخرى';

  @override
  String get emailNotSent => 'تعذّر إرسال الرسالة. حاول لاحقًا.';

  @override
  String get wrongPassword => 'البريد أو كلمة المرور غير صحيحة';

  @override
  String get noUser => 'لا يوجد حساب بهذا البريد';

  @override
  String get emailTaken => 'يوجد حساب بهذا البريد';

  @override
  String get badEmail => 'تأكد من صحة بريدك';

  @override
  String get weakPassword => 'اختر كلمة مرور أقوى';

  @override
  String get tooManyRequests => 'محاولات كثيرة. حاول بعد دقيقة.';

  @override
  String get checkInternet => 'تأكد من اتصالك بالإنترنت';

  @override
  String get otherSignIn => 'يوجد حساب بهذا البريد. سجّل الدخول بطريقة أخرى.';

  @override
  String get createYourAccount => 'أنشئ حسابك';

  @override
  String get promise => 'اسأل مستنداتك، وشاهد السطر نفسه';

  @override
  String get email => 'البريد الإلكتروني';

  @override
  String get writeEmail => 'اكتب بريدًا صحيحًا';

  @override
  String get password => 'كلمة المرور';

  @override
  String get enterPassword => 'أدخل كلمة المرور';

  @override
  String get shortPassword => 'كلمة المرور 6 أحرف على الأقل';

  @override
  String get passwordAgain => 'كلمة المرور مرة أخرى';

  @override
  String get confirmPassword => 'أكّد كلمة المرور';

  @override
  String get passwordsDiffer => 'كلمتا المرور غير متطابقتين';

  @override
  String get createAccount => 'إنشاء حساب';

  @override
  String get logIn => 'تسجيل الدخول';

  @override
  String get haveAccount => 'لدي حساب';

  @override
  String get amNew => 'أنا جديد هنا، إنشاء حساب';

  @override
  String get hidePassword => 'إخفاء كلمة المرور';

  @override
  String get showPassword => 'إظهار كلمة المرور';

  @override
  String get offline => 'لا يوجد اتصال. تحقق من الإنترنت وحاول مرة أخرى.';

  @override
  String get fileTooLarge => 'هذا الملف أكبر من 20 ميغابايت.';

  @override
  String get needsSearchAi => 'نزّل الذكاء الاصطناعي للمستندات أولًا.';

  @override
  String get needsFreeAi => 'نزّل الذكاء الاصطناعي المجاني لهذا الهاتف أولًا.';

  @override
  String get needsPhoneAi => 'نزّل الذكاء الاصطناعي لهذا الهاتف أولًا.';

  @override
  String get alreadyAdded => 'هذا الملف موجود في مستنداتك.';

  @override
  String get notProcessed => 'تعذّرت معالجة هذا الملف. حاول مرة أخرى.';

  @override
  String get documentDeleted => 'حُذف هذا المستند.';

  @override
  String get onlyPictures => 'بعض صفحات هذا الملف صور للنص فقط. هل تريد قراءتها الآن؟';

  @override
  String get hasPassword => 'هذا الملف محمي بكلمة مرور. أزلها وحاول مرة أخرى.';

  @override
  String get tooMuchText => 'نص هذا الملف طويل جدًا. قسّمه إلى ملفات أصغر.';

  @override
  String get noText => 'لا يوجد نص في هذا الملف.';

  @override
  String get wrongType => 'تعمل ملفات PDF وWord (.docx) والملفات النصية فقط.';

  @override
  String get damaged => 'هذا الملف تالف وتعذّرت قراءته.';

  @override
  String get onlineNotSetUp =>
      'لم يُجهَّز الذكاء الاصطناعي عبر الإنترنت بعد. استخدم الذكاء الاصطناعي على هاتفك.';

  @override
  String get serverProblem => 'حدثت مشكلة في الخادم. حاول مرة أخرى.';

  @override
  String get downloadStopped => 'توقف التنزيل. تحقق من الإنترنت ومساحة التخزين، ثم حاول مرة أخرى.';

  @override
  String get appClosed => 'أُغلق التطبيق.';

  @override
  String get aiNotStarted => 'تعذّر تشغيل الذكاء الاصطناعي. أغلق التطبيقات الأخرى وحاول مرة أخرى.';

  @override
  String get phoneAiProblem => 'حدثت مشكلة في الذكاء الاصطناعي على هذا الهاتف. حاول مرة أخرى.';

  @override
  String get noAnswerGiven => 'لم يُجب الذكاء الاصطناعي. حاول مرة أخرى.';

  @override
  String get tooLittleMemory => 'ذاكرة هذا الهاتف لا تكفي له.';

  @override
  String get gemmaNote => 'يعمل على هذا الهاتف، حتى بدون إنترنت.';

  @override
  String get openRouterNote =>
      'يعمل عبر الإنترنت على نماذج مجانية متغيرة وبحد يومي. تُرسل أسئلتك إليه والنصوص المطابقة من مستنداتك إلى OpenRouter.';

  @override
  String get openAiNote =>
      'يعمل عبر الإنترنت ويمكنه البحث في الويب. تُرسل أسئلتك إليه والنصوص المطابقة من مستنداتك إلى OpenAI.';

  @override
  String get checking => 'جارٍ التحقق...';

  @override
  String get notOnPhone => 'ليس على هذا الهاتف';

  @override
  String get always => 'متاح دائمًا';

  @override
  String get notSetUp => 'لم يُجهَّز بعد';

  @override
  String get notReachable => 'غير متاح الآن';

  @override
  String get rechargeNeeded => 'يلزم الشحن: نفد الرصيد';

  @override
  String get limitToday => 'اكتمل حد اليوم';

  @override
  String get available => 'متاح';

  @override
  String get badRequest => 'أرسل التطبيق طلبًا غير صحيح. حدّث التطبيق وحاول مرة أخرى.';

  @override
  String get signInExpired => 'انتهت جلستك. سجّل الدخول مرة أخرى.';

  @override
  String get verifyFirst => 'أكّد بريدك الإلكتروني أولًا.';

  @override
  String get notFound => 'غير موجود.';

  @override
  String get freeLimitTomorrow =>
      'بلغ الذكاء الاصطناعي المجاني عبر الإنترنت حده اليوم. استخدم الذكاء الاصطناعي على هاتفك، أو حاول غدًا.';

  @override
  String get aiRefused => 'رفض OpenAI الإجابة عن هذا السؤال.';

  @override
  String get answerTooLong => 'كانت الإجابة طويلة جدًا. اسأل سؤالًا أكثر تحديدًا.';

  @override
  String get openAiBusy => 'OpenAI مشغول الآن. حاول بعد دقيقة.';

  @override
  String get freeNoAnswer =>
      'لم يُجب الذكاء الاصطناعي المجاني عبر الإنترنت. حاول مرة أخرى، أو استخدم الذكاء الاصطناعي على هاتفك.';

  @override
  String get freeBusy =>
      'نماذج الذكاء الاصطناعي المجانية مشغولة. حاول مرة أخرى، أو استخدم الذكاء الاصطناعي على هاتفك.';

  @override
  String get noCredit => 'نفد رصيد حساب الذكاء الاصطناعي المدفوع. استخدم نموذجًا مجانيًا.';

  @override
  String get openAiKey => 'مفتاح OpenAI لا يعمل. اختر نموذجًا مجانيًا.';

  @override
  String get openAiNotSetUp => 'لم يُجهَّز نموذج OpenAI بعد. اختر نموذجًا مجانيًا.';

  @override
  String get freeNotWorking =>
      'الذكاء الاصطناعي المجاني عبر الإنترنت لا يعمل. استخدم الذكاء الاصطناعي على هاتفك.';

  @override
  String get freeNotSetUp =>
      'لم يُجهَّز الذكاء الاصطناعي المجاني عبر الإنترنت بعد. استخدم الذكاء الاصطناعي على هاتفك.';

  @override
  String get openAiUnavailable => 'OpenAI غير متاح الآن. حاول مرة أخرى.';

  @override
  String get paidLimitToday => 'اكتمل الحد اليومي للنموذج المدفوع. حاول غدًا، أو استخدم نموذجًا مجانيًا.';

  @override
  String get tooManyCalls => 'طلبات كثيرة خلال ساعة. حاول لاحقًا، أو استخدم الذكاء الاصطناعي على هاتفك.';

  @override
  String hourlyLimit(int n) {
    return 'وصلت إلى حد $n سؤالًا في الساعة. حاول لاحقًا، أو استخدم الذكاء الاصطناعي على هاتفك.';
  }

  @override
  String freeLimitToday(int n) {
    return 'وصلت إلى حد $n سؤالًا مجانيًا عبر الإنترنت لهذا اليوم. استخدم الذكاء الاصطناعي على هاتفك، أو حاول غدًا.';
  }

  @override
  String get budgetReached => 'اكتمل حد الإنفاق على OpenAI. استخدم نموذجًا مجانيًا.';

  @override
  String minutesAgo(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'قبل $n دقيقة',
      many: 'قبل $n دقيقة',
      few: 'قبل $n دقائق',
      two: 'قبل دقيقتين',
      one: 'قبل دقيقة',
      zero: 'الآن',
    );
    return '$_temp0';
  }

  @override
  String hoursAgo(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'قبل $n ساعة',
      many: 'قبل $n ساعة',
      few: 'قبل $n ساعات',
      two: 'قبل ساعتين',
      one: 'قبل ساعة',
      zero: 'الآن',
    );
    return '$_temp0';
  }

  @override
  String daysAgo(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'قبل $n يوم',
      many: 'قبل $n يومًا',
      few: 'قبل $n أيام',
      two: 'قبل يومين',
      one: 'أمس',
      zero: 'اليوم',
    );
    return '$_temp0';
  }

  @override
  String readyPages(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n صفحة',
      many: '$n صفحة',
      few: '$n صفحات',
      two: 'صفحتان',
      one: 'صفحة واحدة',
      zero: 'بلا صفحات',
    );
    return 'جاهز، $_temp0';
  }

  @override
  String preparing(int percent) {
    return 'جارٍ تجهيز المستند: $percent%';
  }

  @override
  String deleteDocumentText(String name) {
    return 'سيُحذف \"$name\" نهائيًا. تبقى الإجابات القديمة في محادثاتك.';
  }

  @override
  String deleteNamed(String name) {
    return 'حذف $name';
  }

  @override
  String chatUses(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'تستخدم هذه المحادثة $n مستند',
      many: 'تستخدم هذه المحادثة $n مستندًا',
      few: 'تستخدم هذه المحادثة $n مستندات',
      two: 'تستخدم هذه المحادثة مستندين',
      one: 'تستخدم هذه المحادثة مستندًا واحدًا',
      zero: 'تستخدم هذه المحادثة كل المستندات',
    );
    return '$_temp0';
  }

  @override
  String page(int n) {
    return 'صفحة $n';
  }

  @override
  String pageShort(int n) {
    return 'ص $n';
  }

  @override
  String oneDownload(String size) {
    return 'تنزيل واحد بحجم $size. استخدم Wi-Fi.';
  }

  @override
  String downloading(int percent) {
    return 'جارٍ تنزيل الذكاء الاصطناعي: $percent%';
  }

  @override
  String sentLink(String email) {
    return 'أرسلنا رابطًا إلى $email. افتحه، وسيتابع التطبيق وحده.';
  }

  @override
  String sendAgainIn(int n) {
    return 'إعادة الإرسال بعد $n ث';
  }

  @override
  String continueWith(String name) {
    return 'المتابعة باستخدام $name';
  }

  @override
  String tooManyDocuments(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'لديك $n مستند. احذف واحدًا أولًا.',
      many: 'لديك $n مستندًا. احذف واحدًا أولًا.',
      few: 'لديك $n مستندات. احذف واحدًا أولًا.',
      two: 'لديك مستندان. احذف واحدًا أولًا.',
      one: 'لديك مستند واحد. احذفه أولًا.',
    );
    return '$_temp0';
  }

  @override
  String tooManyPages(int n) {
    return 'في هذا الملف أكثر من $n صفحة.';
  }

  @override
  String needsDownloadOf(String size) {
    return 'يحتاج إلى تنزيل واحد بحجم $size';
  }

  @override
  String notEnoughStorage(String gb) {
    return 'مساحة التخزين لا تكفي. يحتاج الذكاء الاصطناعي إلى $gb غيغابايت إضافية.';
  }

  @override
  String workingLeft(String usd) {
    return 'يعمل: بقي نحو \$$usd';
  }

  @override
  String freeQuestions(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'بقي $n سؤال مجاني اليوم',
      many: 'بقي $n سؤالًا مجانيًا اليوم',
      few: 'بقيت $n أسئلة مجانية اليوم',
      two: 'بقي سؤالان مجانيان اليوم',
      one: 'بقي سؤال مجاني واحد اليوم',
      zero: 'لم يبقَ أي سؤال مجاني اليوم',
    );
    return 'متاح: $_temp0';
  }

  @override
  String get language => 'اللغة';

  @override
  String get otherFile => 'هذا ملف مختلف. اختر الملف نفسه.';

  @override
  String get pageView => 'الصفحة';

  @override
  String get textView => 'النص';

  @override
  String get backToLine => 'العودة إلى السطر';

  @override
  String get lineNotFound => 'تعذّر العثور على السطر في هذه الصفحة. انظر النص.';

  @override
  String get pagesNotHere => 'صفحات هذا الملف ليست على هذا الهاتف.';

  @override
  String get scanNotHere => 'صور هذه الأوراق موجودة فقط على الهاتف الذي التقطها.';

  @override
  String get chooseFile => 'اختر الملف';

  @override
  String get readFromPhoto => 'قُرئ من صورة. تحقّق من الرقم.';

  @override
  String get openWholePage => 'افتح الصفحة كاملة';

  @override
  String pageOf(int n, int count) {
    return 'صفحة $n من $count';
  }

  @override
  String tooManyPictures(int n) {
    return 'أكثر من $n صفحة في هذا الملف صور للنص فقط.';
  }

  @override
  String get readThem => 'اقرأها';

  @override
  String get scanPaper => 'تصوير ورقة';

  @override
  String get scanPaperHint => 'التقط صورًا للصفحات';

  @override
  String get scannerMissing => 'تعذر تشغيل الماسح. اتصل بالإنترنت مرة واحدة ليحصل عليه الهاتف.';

  @override
  String get scannerCamera => 'تعذّر تشغيل الماسح. اسمح باستخدام الكاميرا من الإعدادات.';

  @override
  String readingPage(int n, int count) {
    return 'قراءة الصفحة $n من $count';
  }

  @override
  String get notReadable => 'تعذرت قراءة الصفحات. حاول مرة أخرى.';

  @override
  String get noTextFound => 'لم يُعثر على نص في الصفحات.';

  @override
  String get checkText => 'راجع النص';

  @override
  String placesToCheck(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n موضع للمراجعة',
      many: '$n موضعًا للمراجعة',
      few: '$n مواضع للمراجعة',
      two: 'موضعان للمراجعة',
      one: 'موضع واحد للمراجعة',
    );
    return '$_temp0';
  }

  @override
  String get allChecked => 'تمت مراجعة كل شيء';

  @override
  String get startChecking => 'ابدأ المراجعة';

  @override
  String get addToDocuments => 'أضف إلى المستندات';

  @override
  String get comparePhoto => 'قارن مع الصورة';

  @override
  String get wordRight => 'صحيح';

  @override
  String get later => 'لاحقًا';

  @override
  String get nameOfScan => 'الاسم';

  @override
  String scanOf(String date) {
    return 'ورقة $date';
  }

  @override
  String get addUnchecked => 'هل تضيفه دون مراجعة؟';

  @override
  String addUncheckedText(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'بقي $n موضع',
      many: 'بقي $n موضعًا',
      few: 'بقيت $n مواضع',
      two: 'بقي موضعان',
      one: 'بقي موضع واحد',
    );
    return '$_temp0 دون مراجعة. ستنبهك المصادر التي تستخدمها إلى ذلك.';
  }

  @override
  String get keepChecking => 'تابع المراجعة';

  @override
  String get addAnyway => 'أضف على أي حال';

  @override
  String get stopWithoutSaving => 'هل تخرج دون حفظ؟';

  @override
  String get stopWithoutSavingText => 'لم تُحفظ هذه الصفحات ولا تصحيحاتك بعد.';

  @override
  String get stop => 'خروج';

  @override
  String get arabicTable =>
      'تبدو هذه الصفحة جدولًا. كثيرًا ما تُقرأ الجداول العربية خطأً، فقارن كل رقم بالصورة.';

  @override
  String get nextPage => 'الصفحة التالية';

  @override
  String get previousPage => 'الصفحة السابقة';

  @override
  String losingUnfinished(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n مستند لم تكتمل وستُفقد.',
      many: '$n مستندًا لم تكتمل وستُفقد.',
      few: '$n مستندات لم تكتمل وستُفقد.',
      two: 'مستندان لم يكتملا وسيُفقدان.',
      one: 'مستند واحد لم يكتمل وسيُفقد.',
    );
    return '$_temp0';
  }

  @override
  String losingScans(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'صور $n مستند مصوَّر',
      many: 'صور $n مستندًا مصوَّرًا',
      few: 'صور $n مستندات مصوَّرة',
      two: 'صور مستندين مصوَّرين',
      one: 'صور مستند مصوَّر واحد',
    );
    return '$_temp0 موجودة على هذا الهاتف فقط وستُحذف. يبقى النص محفوظًا.';
  }

  @override
  String get share => 'مشاركة';

  @override
  String get picture => 'صورة';

  @override
  String get sources => 'المصادر';

  @override
  String get tooLongForPicture => 'هذه الإجابة أطول من أن تتسع لها صورة واحدة. اختر PDF أو نصًا.';

  @override
  String andMoreSources(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'و$n مصدر آخر',
      many: 'و$n مصدرًا آخر',
      few: 'و$n مصادر أخرى',
      two: 'ومصدران آخران',
      one: 'ومصدر آخر',
    );
    return '$_temp0';
  }
}
