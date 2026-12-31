# The AI on the phone, 20 questions kept aside

31 December 2026, in an Android emulator, with `integration_test/measure_answers.dart`. Search: EmbeddingGemma 300M, the best 6 of
60 passages. Answers: Gemma 4 E2B. Each question was asked once, and the settings were not changed after it.

| | |
|---|---|
| Right passage was found | 16 of 17 |
| The answer cites the right passage | 16 of 17 |
| The answer quotes the exact sentence | 16 of 17 |
| Questions without an answer that were refused | 3 of 3 |
| Answered in the language of the question | 20 of 20 |

In `ar-09` the search missed the passage. The app then said that the documents do not cover it.

The search had been tried on these questions once before, to compare two models. The answers had not.

| Question | Answer | Expected |
|---|---|---|
| `ar-03` غبت بسبب المرض ثلاثة أيام، ما الورقة المطلوبة ومتى أسلمها؟ | إذا زادت الإجازة المرضية على يومين، يجب تقديم تقرير طبي خلال ثلاثة أيام [1]. | تقرير طبي خلال ثلاثة أيام |
| `ar-06` بكم استئجار المولد GN-80 في الشهر؟ | السعر الشهري للمولد الكهربائي الكبير GN-80 هو 10,800 ريال [1]. | 10,800 ريال |
| `ar-09` ما أجرة المشغل اليومية؟ | لا توجد معلومات في المستندات تغطي أجرة المشغل اليومية. | 550 ريالا لثماني ساعات |
| `ar-12` كم سعر دورة تشغيل الرافعة الشوكية المعتمدة؟ | دورة مشغّل الرافعة الشوكية المعتمدة مدتها ثلاثة أيام وتكلفتها 900 ريال للشخص [1]. | 900 ريال للشخص |
| `ar-15` كم يجب أن يكون ارتفاع الحمولة عن الأرض أثناء السير؟ | تُحمل الحمولة على ارتفاع 15 سنتيمترًا من الأرض أثناء السير [1]. | 15 سنتيمترا |
| `ar-17` كم سنة تحتفظ الشركة بسجلات الصيانة؟ | تحتفظ سجلات الصيانة لمدة خمس سنوات [1]. | خمس سنوات |
| `ar-20` ما قيمة المكافأة إذا رشحت صديقًا للعمل وتم توظيفه؟ | إذا رشحت شخصًا وتم توظيفه، تحصل على مكافأة قدرها 1,500 ريال بعد أن يكمل فترة التجربة [1]. | 1,500 ريال بعد فترة التجربة |
| `en-02` What rate is paid for extra hours? | Each overtime hour is paid at 150% of the basic hourly wage [1]. Overtime is paid with the salary of the following month [2]. | 150% of the basic hourly wage |
| `en-06` How high can the electric forklift lift? | The electric forklift FL-180E lifts up to 5.5 metres [1]. | 5.5 metres |
| `en-09` Can I rent the crane without an operator? | It is only rented with our own operator [1]. | No, only with our own operator |
| `en-12` My account is locked after wrong passwords. How long does that last? | After five wrong attempts, the account is locked for one hour [1]. | One hour |
| `en-15` From what height do I need a harness? | A harness is required above 1.8 metres [1]. | Above 1.8 metres |
| `en-18` How much do I pay for accidental damage at most? | For accidental damage, the customer pays at most 5,000 SAR per event if the accident was reported within 24 hours [1]. | 5,000 SAR per event |
| `en-20` How long is the location of a rented machine kept? | The location of every rented machine is stored for 90 days [1]. This location data is used only for theft, maintenance, and collection [1]. | 90 days |
| `cross-02` ما الحمولة القصوى لمنصة الرافعة المقصية SL-12؟ | تحمل المنصة 320 كجم، وهو ما يعادل شخصين مع الأدوات [1]. | 320 كجم |
| `cross-04` كم غرامة التأخر في سداد الفاتورة؟ | تُضاف رسوم تأخير قدرها 2% شهريًا بعد مرور 30 يومًا دون دفع [1]. | 2% في الشهر |
| `cross-08` How much is the deposit for a new customer? | The new customer pays a deposit equal to seven days' rent [1]. | Seven days of rent |
| `none-02` كم سعر استئجار شاحنة خلط الخرسانة؟ | لا تغطي المستندات هذا السؤال. | refusal |
| `none-04` كم مدة إجازة الاختبارات للموظف الذي يدرس في الجامعة؟ | الوثائق لا تغطي مدة إجازة الاختبارات للموظف الذي يدرس في الجامعة. | refusal |
| `none-09` What is the maximum weight of the EX-210 bucket teeth? | The search results do not cover what is the maximum weight of the EX-210 bucket teeth. | refusal |
