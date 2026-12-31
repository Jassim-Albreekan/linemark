import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'l10n_ar.dart';
import 'l10n_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of L10n
/// returned by `L10n.of(context)`.
///
/// Applications need to include `L10n.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/l10n.dart';
///
/// return MaterialApp(
///   localizationsDelegates: L10n.localizationsDelegates,
///   supportedLocales: L10n.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the L10n.supportedLocales
/// property.
abstract class L10n {
  L10n(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static L10n of(BuildContext context) {
    return Localizations.of<L10n>(context, L10n)!;
  }

  static const LocalizationsDelegate<L10n> delegate = _L10nDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en'), Locale('ar')];

  /// No description provided for @newChat.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get newChat;

  /// No description provided for @chats.
  ///
  /// In en, this message translates to:
  /// **'Chats'**
  String get chats;

  /// No description provided for @noChats.
  ///
  /// In en, this message translates to:
  /// **'No chats yet'**
  String get noChats;

  /// No description provided for @chatOptions.
  ///
  /// In en, this message translates to:
  /// **'Chat options'**
  String get chatOptions;

  /// No description provided for @rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// No description provided for @renameChat.
  ///
  /// In en, this message translates to:
  /// **'Rename chat'**
  String get renameChat;

  /// No description provided for @title.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get title;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @deleteChat.
  ///
  /// In en, this message translates to:
  /// **'Delete this chat?'**
  String get deleteChat;

  /// No description provided for @deleteChatText.
  ///
  /// In en, this message translates to:
  /// **'Its messages will be deleted permanently. Your documents stay.'**
  String get deleteChatText;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @accountOptions.
  ///
  /// In en, this message translates to:
  /// **'Account options'**
  String get accountOptions;

  /// No description provided for @privacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get privacy;

  /// No description provided for @deleteAccount.
  ///
  /// In en, this message translates to:
  /// **'Delete my account'**
  String get deleteAccount;

  /// No description provided for @deleteAccountAsk.
  ///
  /// In en, this message translates to:
  /// **'Delete your account?'**
  String get deleteAccountAsk;

  /// No description provided for @deleteAccountText.
  ///
  /// In en, this message translates to:
  /// **'Your account, your chats and your documents will be deleted permanently, here and in the cloud.'**
  String get deleteAccountText;

  /// No description provided for @deletingAccount.
  ///
  /// In en, this message translates to:
  /// **'Deleting your account...'**
  String get deletingAccount;

  /// No description provided for @documents.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get documents;

  /// No description provided for @now.
  ///
  /// In en, this message translates to:
  /// **'now'**
  String get now;

  /// No description provided for @yesterday.
  ///
  /// In en, this message translates to:
  /// **'yesterday'**
  String get yesterday;

  /// No description provided for @chatsNotLoaded.
  ///
  /// In en, this message translates to:
  /// **'Your chats could not be loaded.'**
  String get chatsNotLoaded;

  /// No description provided for @chatNotLoaded.
  ///
  /// In en, this message translates to:
  /// **'This chat could not be loaded.'**
  String get chatNotLoaded;

  /// No description provided for @documentsNotLoaded.
  ///
  /// In en, this message translates to:
  /// **'Your documents could not be loaded.'**
  String get documentsNotLoaded;

  /// No description provided for @notSaved.
  ///
  /// In en, this message translates to:
  /// **'The last change could not be saved.'**
  String get notSaved;

  /// No description provided for @pageNotOpened.
  ///
  /// In en, this message translates to:
  /// **'This page could not be opened.'**
  String get pageNotOpened;

  /// No description provided for @tryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

  /// No description provided for @didNotWork.
  ///
  /// In en, this message translates to:
  /// **'That did not work. Try again.'**
  String get didNotWork;

  /// No description provided for @wentWrong.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get wentWrong;

  /// No description provided for @noAnswerYet.
  ///
  /// In en, this message translates to:
  /// **'No answer yet.'**
  String get noAnswerYet;

  /// No description provided for @answerFailed.
  ///
  /// In en, this message translates to:
  /// **'This answer failed. Try again.'**
  String get answerFailed;

  /// No description provided for @stopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get stopped;

  /// No description provided for @writing.
  ///
  /// In en, this message translates to:
  /// **'Writing the answer'**
  String get writing;

  /// No description provided for @copy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// No description provided for @copied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get copied;

  /// No description provided for @readAloud.
  ///
  /// In en, this message translates to:
  /// **'Read aloud'**
  String get readAloud;

  /// No description provided for @stopReading.
  ///
  /// In en, this message translates to:
  /// **'Stop reading'**
  String get stopReading;

  /// No description provided for @webPage.
  ///
  /// In en, this message translates to:
  /// **'Web page'**
  String get webPage;

  /// No description provided for @askAnything.
  ///
  /// In en, this message translates to:
  /// **'Ask anything'**
  String get askAnything;

  /// No description provided for @listening.
  ///
  /// In en, this message translates to:
  /// **'Listening...'**
  String get listening;

  /// No description provided for @speak.
  ///
  /// In en, this message translates to:
  /// **'Speak'**
  String get speak;

  /// No description provided for @stopListening.
  ///
  /// In en, this message translates to:
  /// **'Stop listening'**
  String get stopListening;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @stopAnswer.
  ///
  /// In en, this message translates to:
  /// **'Stop the answer'**
  String get stopAnswer;

  /// No description provided for @noMicrophone.
  ///
  /// In en, this message translates to:
  /// **'The microphone is not available. Check the permission in Settings.'**
  String get noMicrophone;

  /// No description provided for @whatToFind.
  ///
  /// In en, this message translates to:
  /// **'What do you want to find?'**
  String get whatToFind;

  /// No description provided for @emptyNoDocuments.
  ///
  /// In en, this message translates to:
  /// **'Add a PDF, Word or text file, in Arabic or English. Then ask about it.'**
  String get emptyNoDocuments;

  /// No description provided for @emptyWithDocuments.
  ///
  /// In en, this message translates to:
  /// **'When an answer comes from a document, you see the exact line.'**
  String get emptyWithDocuments;

  /// No description provided for @addDocument.
  ///
  /// In en, this message translates to:
  /// **'Add a document'**
  String get addDocument;

  /// No description provided for @chooseDocuments.
  ///
  /// In en, this message translates to:
  /// **'Choose documents'**
  String get chooseDocuments;

  /// No description provided for @allDocuments.
  ///
  /// In en, this message translates to:
  /// **'All documents'**
  String get allDocuments;

  /// No description provided for @moreChoices.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get moreChoices;

  /// No description provided for @documentsForChat.
  ///
  /// In en, this message translates to:
  /// **'Documents for this chat'**
  String get documentsForChat;

  /// No description provided for @uploadDocument.
  ///
  /// In en, this message translates to:
  /// **'Upload a document'**
  String get uploadDocument;

  /// No description provided for @fileKinds.
  ///
  /// In en, this message translates to:
  /// **'PDF, Word or text'**
  String get fileKinds;

  /// No description provided for @useDocuments.
  ///
  /// In en, this message translates to:
  /// **'Use these documents'**
  String get useDocuments;

  /// No description provided for @noDocuments.
  ///
  /// In en, this message translates to:
  /// **'No documents yet.'**
  String get noDocuments;

  /// No description provided for @noDocumentsHint.
  ///
  /// In en, this message translates to:
  /// **'Add a PDF, Word or text file, in Arabic or English, and ask about it.'**
  String get noDocumentsHint;

  /// No description provided for @reading.
  ///
  /// In en, this message translates to:
  /// **'Reading...'**
  String get reading;

  /// No description provided for @deleteDocument.
  ///
  /// In en, this message translates to:
  /// **'Delete this document?'**
  String get deleteDocument;

  /// No description provided for @ready.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get ready;

  /// No description provided for @fileNotRead.
  ///
  /// In en, this message translates to:
  /// **'This file could not be read.'**
  String get fileNotRead;

  /// No description provided for @waiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting...'**
  String get waiting;

  /// No description provided for @documentDeletedQuote.
  ///
  /// In en, this message translates to:
  /// **'This document was deleted. Only the quoted part is still available.'**
  String get documentDeletedQuote;

  /// No description provided for @passageNotLoaded.
  ///
  /// In en, this message translates to:
  /// **'The full passage could not be loaded.'**
  String get passageNotLoaded;

  /// No description provided for @aiFreeReason.
  ///
  /// In en, this message translates to:
  /// **'The free AI works on this phone, also without internet.'**
  String get aiFreeReason;

  /// No description provided for @aiSearchReason.
  ///
  /// In en, this message translates to:
  /// **'To search your documents, this phone needs a small AI.'**
  String get aiSearchReason;

  /// No description provided for @aiReadReason.
  ///
  /// In en, this message translates to:
  /// **'To read documents, this phone needs a small AI.'**
  String get aiReadReason;

  /// No description provided for @aiReady.
  ///
  /// In en, this message translates to:
  /// **'The AI is ready'**
  String get aiReady;

  /// No description provided for @download.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get download;

  /// No description provided for @checkingDownload.
  ///
  /// In en, this message translates to:
  /// **'Checking the download...'**
  String get checkingDownload;

  /// No description provided for @keepOpen.
  ///
  /// In en, this message translates to:
  /// **'Keep the app open. If it stops, it goes on from the same place.'**
  String get keepOpen;

  /// No description provided for @aiModel.
  ///
  /// In en, this message translates to:
  /// **'AI model'**
  String get aiModel;

  /// No description provided for @chooseModel.
  ///
  /// In en, this message translates to:
  /// **'Choose the AI model'**
  String get chooseModel;

  /// No description provided for @chosen.
  ///
  /// In en, this message translates to:
  /// **'Chosen'**
  String get chosen;

  /// No description provided for @free.
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get free;

  /// No description provided for @paid.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get paid;

  /// No description provided for @checkEmail.
  ///
  /// In en, this message translates to:
  /// **'Check your email'**
  String get checkEmail;

  /// No description provided for @yourEmail.
  ///
  /// In en, this message translates to:
  /// **'your email'**
  String get yourEmail;

  /// No description provided for @otherAccount.
  ///
  /// In en, this message translates to:
  /// **'Use another account'**
  String get otherAccount;

  /// No description provided for @sendEmailAgain.
  ///
  /// In en, this message translates to:
  /// **'Send the email again'**
  String get sendEmailAgain;

  /// No description provided for @emailNotSent.
  ///
  /// In en, this message translates to:
  /// **'The email could not be sent. Try again later.'**
  String get emailNotSent;

  /// No description provided for @wrongPassword.
  ///
  /// In en, this message translates to:
  /// **'Incorrect email or password'**
  String get wrongPassword;

  /// No description provided for @noUser.
  ///
  /// In en, this message translates to:
  /// **'User is not found'**
  String get noUser;

  /// No description provided for @emailTaken.
  ///
  /// In en, this message translates to:
  /// **'This email already has an account'**
  String get emailTaken;

  /// No description provided for @badEmail.
  ///
  /// In en, this message translates to:
  /// **'Please make sure your email is correct'**
  String get badEmail;

  /// No description provided for @weakPassword.
  ///
  /// In en, this message translates to:
  /// **'Please choose a stronger password'**
  String get weakPassword;

  /// No description provided for @tooManyRequests.
  ///
  /// In en, this message translates to:
  /// **'Too many requests, try again after 1 minute'**
  String get tooManyRequests;

  /// No description provided for @checkInternet.
  ///
  /// In en, this message translates to:
  /// **'Make sure you are connected to the internet'**
  String get checkInternet;

  /// No description provided for @otherSignIn.
  ///
  /// In en, this message translates to:
  /// **'This email already has an account. Sign in another way.'**
  String get otherSignIn;

  /// No description provided for @createYourAccount.
  ///
  /// In en, this message translates to:
  /// **'Create your account'**
  String get createYourAccount;

  /// No description provided for @promise.
  ///
  /// In en, this message translates to:
  /// **'Ask your documents, see the exact line'**
  String get promise;

  /// No description provided for @email.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get email;

  /// No description provided for @writeEmail.
  ///
  /// In en, this message translates to:
  /// **'Please write a correct email'**
  String get writeEmail;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @enterPassword.
  ///
  /// In en, this message translates to:
  /// **'Please enter a password'**
  String get enterPassword;

  /// No description provided for @shortPassword.
  ///
  /// In en, this message translates to:
  /// **'Password must be at least 6 characters'**
  String get shortPassword;

  /// No description provided for @passwordAgain.
  ///
  /// In en, this message translates to:
  /// **'Password again'**
  String get passwordAgain;

  /// No description provided for @confirmPassword.
  ///
  /// In en, this message translates to:
  /// **'Please confirm your password'**
  String get confirmPassword;

  /// No description provided for @passwordsDiffer.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match'**
  String get passwordsDiffer;

  /// No description provided for @createAccount.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get createAccount;

  /// No description provided for @logIn.
  ///
  /// In en, this message translates to:
  /// **'Log in'**
  String get logIn;

  /// No description provided for @haveAccount.
  ///
  /// In en, this message translates to:
  /// **'I already have an account'**
  String get haveAccount;

  /// No description provided for @amNew.
  ///
  /// In en, this message translates to:
  /// **'I am new here, create an account'**
  String get amNew;

  /// No description provided for @hidePassword.
  ///
  /// In en, this message translates to:
  /// **'Hide the password'**
  String get hidePassword;

  /// No description provided for @showPassword.
  ///
  /// In en, this message translates to:
  /// **'Show the password'**
  String get showPassword;

  /// No description provided for @offline.
  ///
  /// In en, this message translates to:
  /// **'No connection. Check your internet and try again.'**
  String get offline;

  /// No description provided for @fileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This file is larger than 20 MB.'**
  String get fileTooLarge;

  /// No description provided for @needsSearchAi.
  ///
  /// In en, this message translates to:
  /// **'Download the AI for documents first.'**
  String get needsSearchAi;

  /// No description provided for @needsFreeAi.
  ///
  /// In en, this message translates to:
  /// **'Download the free AI for this phone first.'**
  String get needsFreeAi;

  /// No description provided for @needsPhoneAi.
  ///
  /// In en, this message translates to:
  /// **'Download the AI for this phone first.'**
  String get needsPhoneAi;

  /// No description provided for @alreadyAdded.
  ///
  /// In en, this message translates to:
  /// **'This file is already in your documents.'**
  String get alreadyAdded;

  /// No description provided for @notProcessed.
  ///
  /// In en, this message translates to:
  /// **'This file could not be processed. Try again.'**
  String get notProcessed;

  /// No description provided for @documentDeleted.
  ///
  /// In en, this message translates to:
  /// **'This document was deleted.'**
  String get documentDeleted;

  /// No description provided for @onlyPictures.
  ///
  /// In en, this message translates to:
  /// **'Some pages of this file are only pictures of text. Read them now?'**
  String get onlyPictures;

  /// No description provided for @hasPassword.
  ///
  /// In en, this message translates to:
  /// **'This file has a password. Remove it and try again.'**
  String get hasPassword;

  /// No description provided for @tooMuchText.
  ///
  /// In en, this message translates to:
  /// **'This file has too much text. Split it into smaller files.'**
  String get tooMuchText;

  /// No description provided for @noText.
  ///
  /// In en, this message translates to:
  /// **'This file has no text.'**
  String get noText;

  /// No description provided for @wrongType.
  ///
  /// In en, this message translates to:
  /// **'Only PDF, Word (.docx) and text files work.'**
  String get wrongType;

  /// No description provided for @damaged.
  ///
  /// In en, this message translates to:
  /// **'This file is damaged and could not be read.'**
  String get damaged;

  /// No description provided for @onlineNotSetUp.
  ///
  /// In en, this message translates to:
  /// **'The online AI is not set up yet. Use the AI on your phone.'**
  String get onlineNotSetUp;

  /// No description provided for @serverProblem.
  ///
  /// In en, this message translates to:
  /// **'The server had a problem. Try again.'**
  String get serverProblem;

  /// No description provided for @downloadStopped.
  ///
  /// In en, this message translates to:
  /// **'The download stopped. Check your internet and free storage, then try again.'**
  String get downloadStopped;

  /// No description provided for @appClosed.
  ///
  /// In en, this message translates to:
  /// **'The app was closed.'**
  String get appClosed;

  /// No description provided for @aiNotStarted.
  ///
  /// In en, this message translates to:
  /// **'The AI could not start. Close other apps and try again.'**
  String get aiNotStarted;

  /// No description provided for @phoneAiProblem.
  ///
  /// In en, this message translates to:
  /// **'The AI on this phone had a problem. Try again.'**
  String get phoneAiProblem;

  /// No description provided for @noAnswerGiven.
  ///
  /// In en, this message translates to:
  /// **'The AI gave no answer. Try again.'**
  String get noAnswerGiven;

  /// No description provided for @tooLittleMemory.
  ///
  /// In en, this message translates to:
  /// **'This phone has too little memory for it.'**
  String get tooLittleMemory;

  /// No description provided for @gemmaNote.
  ///
  /// In en, this message translates to:
  /// **'Runs on this phone, also without internet.'**
  String get gemmaNote;

  /// No description provided for @openRouterNote.
  ///
  /// In en, this message translates to:
  /// **'Runs in the cloud, on changing free models with a daily limit. Your questions to it and matching document text are sent to OpenRouter.'**
  String get openRouterNote;

  /// No description provided for @openAiNote.
  ///
  /// In en, this message translates to:
  /// **'Runs in the cloud and can search the internet. Your questions to it and matching document text are sent to OpenAI.'**
  String get openAiNote;

  /// No description provided for @checking.
  ///
  /// In en, this message translates to:
  /// **'Checking...'**
  String get checking;

  /// No description provided for @notOnPhone.
  ///
  /// In en, this message translates to:
  /// **'Not on this phone'**
  String get notOnPhone;

  /// No description provided for @always.
  ///
  /// In en, this message translates to:
  /// **'Always available'**
  String get always;

  /// No description provided for @notSetUp.
  ///
  /// In en, this message translates to:
  /// **'Not set up yet'**
  String get notSetUp;

  /// No description provided for @notReachable.
  ///
  /// In en, this message translates to:
  /// **'Not reachable right now'**
  String get notReachable;

  /// No description provided for @rechargeNeeded.
  ///
  /// In en, this message translates to:
  /// **'Recharge needed: no credit left'**
  String get rechargeNeeded;

  /// No description provided for @limitToday.
  ///
  /// In en, this message translates to:
  /// **'Limit reached for today'**
  String get limitToday;

  /// No description provided for @available.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get available;

  /// No description provided for @badRequest.
  ///
  /// In en, this message translates to:
  /// **'The app sent something wrong. Update the app and try again.'**
  String get badRequest;

  /// No description provided for @signInExpired.
  ///
  /// In en, this message translates to:
  /// **'Your sign-in has expired. Sign in again.'**
  String get signInExpired;

  /// No description provided for @verifyFirst.
  ///
  /// In en, this message translates to:
  /// **'Verify your email address first.'**
  String get verifyFirst;

  /// No description provided for @notFound.
  ///
  /// In en, this message translates to:
  /// **'Not found.'**
  String get notFound;

  /// No description provided for @freeLimitTomorrow.
  ///
  /// In en, this message translates to:
  /// **'The free online AI has reached its limit for today. Use the AI on your phone, or try again tomorrow.'**
  String get freeLimitTomorrow;

  /// No description provided for @aiRefused.
  ///
  /// In en, this message translates to:
  /// **'OpenAI declined to answer this question.'**
  String get aiRefused;

  /// No description provided for @answerTooLong.
  ///
  /// In en, this message translates to:
  /// **'The answer was too long. Ask a narrower question.'**
  String get answerTooLong;

  /// No description provided for @openAiBusy.
  ///
  /// In en, this message translates to:
  /// **'OpenAI is busy. Try again in a minute.'**
  String get openAiBusy;

  /// No description provided for @freeNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'The free online AI gave no answer. Try again, or use the AI on your phone.'**
  String get freeNoAnswer;

  /// No description provided for @freeBusy.
  ///
  /// In en, this message translates to:
  /// **'The free online AIs are busy. Try again, or use the AI on your phone.'**
  String get freeBusy;

  /// No description provided for @noCredit.
  ///
  /// In en, this message translates to:
  /// **'The paid AI account has no credit left. Use a free model.'**
  String get noCredit;

  /// No description provided for @openAiKey.
  ///
  /// In en, this message translates to:
  /// **'The OpenAI key does not work. Choose a free model.'**
  String get openAiKey;

  /// No description provided for @openAiNotSetUp.
  ///
  /// In en, this message translates to:
  /// **'The OpenAI model is not set up yet. Choose a free model.'**
  String get openAiNotSetUp;

  /// No description provided for @freeNotWorking.
  ///
  /// In en, this message translates to:
  /// **'The free online AI does not work. Use the AI on your phone.'**
  String get freeNotWorking;

  /// No description provided for @freeNotSetUp.
  ///
  /// In en, this message translates to:
  /// **'The free online AI is not set up yet. Use the AI on your phone.'**
  String get freeNotSetUp;

  /// No description provided for @openAiUnavailable.
  ///
  /// In en, this message translates to:
  /// **'OpenAI is not available right now. Try again.'**
  String get openAiUnavailable;

  /// No description provided for @paidLimitToday.
  ///
  /// In en, this message translates to:
  /// **'The daily limit for the paid model is reached. Try again tomorrow, or use a free model.'**
  String get paidLimitToday;

  /// No description provided for @tooManyCalls.
  ///
  /// In en, this message translates to:
  /// **'Too many requests in an hour. Try again later, or use the AI on your phone.'**
  String get tooManyCalls;

  /// No description provided for @hourlyLimit.
  ///
  /// In en, this message translates to:
  /// **'You reached the limit of {n} questions in an hour. Try again later, or use the AI on your phone.'**
  String hourlyLimit(int n);

  /// No description provided for @freeLimitToday.
  ///
  /// In en, this message translates to:
  /// **'You reached the limit of {n} free online questions for today. Use the AI on your phone, or try again tomorrow.'**
  String freeLimitToday(int n);

  /// No description provided for @budgetReached.
  ///
  /// In en, this message translates to:
  /// **'The spending limit for OpenAI is reached. Use a free model.'**
  String get budgetReached;

  /// No description provided for @minutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{n} min ago'**
  String minutesAgo(int n);

  /// No description provided for @hoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{n} h ago'**
  String hoursAgo(int n);

  /// No description provided for @daysAgo.
  ///
  /// In en, this message translates to:
  /// **'{n} days ago'**
  String daysAgo(int n);

  /// No description provided for @readyPages.
  ///
  /// In en, this message translates to:
  /// **'Ready, {n, plural, one{1 page} other{{n} pages}}'**
  String readyPages(int n);

  /// No description provided for @preparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing the document: {percent}%'**
  String preparing(int percent);

  /// No description provided for @deleteDocumentText.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" will be deleted permanently. Old answers stay in your chats.'**
  String deleteDocumentText(String name);

  /// No description provided for @deleteNamed.
  ///
  /// In en, this message translates to:
  /// **'Delete {name}'**
  String deleteNamed(String name);

  /// No description provided for @chatUses.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =0{This chat uses all documents} one{This chat uses 1 document} other{This chat uses {n} documents}}'**
  String chatUses(int n);

  /// No description provided for @page.
  ///
  /// In en, this message translates to:
  /// **'Page {n}'**
  String page(int n);

  /// No description provided for @pageShort.
  ///
  /// In en, this message translates to:
  /// **'p. {n}'**
  String pageShort(int n);

  /// No description provided for @oneDownload.
  ///
  /// In en, this message translates to:
  /// **'One download of {size}. Use Wi-Fi.'**
  String oneDownload(String size);

  /// No description provided for @downloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading the AI: {percent}%'**
  String downloading(int percent);

  /// No description provided for @sentLink.
  ///
  /// In en, this message translates to:
  /// **'We sent a link to {email}. Open it, and the app goes on by itself.'**
  String sentLink(String email);

  /// No description provided for @sendAgainIn.
  ///
  /// In en, this message translates to:
  /// **'Send again in {n} s'**
  String sendAgainIn(int n);

  /// No description provided for @continueWith.
  ///
  /// In en, this message translates to:
  /// **'Continue with {name}'**
  String continueWith(String name);

  /// No description provided for @tooManyDocuments.
  ///
  /// In en, this message translates to:
  /// **'You have {n} documents. Delete one first.'**
  String tooManyDocuments(int n);

  /// No description provided for @tooManyPages.
  ///
  /// In en, this message translates to:
  /// **'This file has more than {n} pages.'**
  String tooManyPages(int n);

  /// No description provided for @needsDownloadOf.
  ///
  /// In en, this message translates to:
  /// **'Needs one download of {size}'**
  String needsDownloadOf(String size);

  /// No description provided for @notEnoughStorage.
  ///
  /// In en, this message translates to:
  /// **'Not enough free storage. The AI needs {gb} GB more.'**
  String notEnoughStorage(String gb);

  /// No description provided for @workingLeft.
  ///
  /// In en, this message translates to:
  /// **'Working: about \${usd} left'**
  String workingLeft(String usd);

  /// No description provided for @freeQuestions.
  ///
  /// In en, this message translates to:
  /// **'Available: {n, plural, one{1 free question} other{{n} free questions}} left today'**
  String freeQuestions(int n);

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @otherFile.
  ///
  /// In en, this message translates to:
  /// **'This is a different file. Choose the same one.'**
  String get otherFile;

  /// No description provided for @pageView.
  ///
  /// In en, this message translates to:
  /// **'Page'**
  String get pageView;

  /// No description provided for @textView.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get textView;

  /// No description provided for @backToLine.
  ///
  /// In en, this message translates to:
  /// **'Back to the line'**
  String get backToLine;

  /// No description provided for @lineNotFound.
  ///
  /// In en, this message translates to:
  /// **'The line could not be found on this page. See Text.'**
  String get lineNotFound;

  /// No description provided for @pagesNotHere.
  ///
  /// In en, this message translates to:
  /// **'The pages of this file are not on this phone.'**
  String get pagesNotHere;

  /// No description provided for @scanNotHere.
  ///
  /// In en, this message translates to:
  /// **'The photos of this scan are only on the phone that made it.'**
  String get scanNotHere;

  /// No description provided for @chooseFile.
  ///
  /// In en, this message translates to:
  /// **'Choose the file'**
  String get chooseFile;

  /// No description provided for @readFromPhoto.
  ///
  /// In en, this message translates to:
  /// **'Read from a photo. Check the number.'**
  String get readFromPhoto;

  /// No description provided for @openWholePage.
  ///
  /// In en, this message translates to:
  /// **'Open the whole page'**
  String get openWholePage;

  /// No description provided for @pageOf.
  ///
  /// In en, this message translates to:
  /// **'Page {n} of {count}'**
  String pageOf(int n, int count);

  /// No description provided for @tooManyPictures.
  ///
  /// In en, this message translates to:
  /// **'More than {n} pages of this file are only pictures of text.'**
  String tooManyPictures(int n);

  /// No description provided for @readThem.
  ///
  /// In en, this message translates to:
  /// **'Read them'**
  String get readThem;

  /// No description provided for @scanPaper.
  ///
  /// In en, this message translates to:
  /// **'Scan paper'**
  String get scanPaper;

  /// No description provided for @scanPaperHint.
  ///
  /// In en, this message translates to:
  /// **'Take photos of the pages'**
  String get scanPaperHint;

  /// No description provided for @scannerMissing.
  ///
  /// In en, this message translates to:
  /// **'The scanner could not start. Connect to the internet once, so the phone can get it.'**
  String get scannerMissing;

  /// No description provided for @scannerCamera.
  ///
  /// In en, this message translates to:
  /// **'The scanner could not start. Allow the camera in the settings.'**
  String get scannerCamera;

  /// No description provided for @readingPage.
  ///
  /// In en, this message translates to:
  /// **'Reading page {n} of {count}'**
  String readingPage(int n, int count);

  /// No description provided for @notReadable.
  ///
  /// In en, this message translates to:
  /// **'The pages could not be read. Try again.'**
  String get notReadable;

  /// No description provided for @noTextFound.
  ///
  /// In en, this message translates to:
  /// **'No text was found on the pages.'**
  String get noTextFound;

  /// No description provided for @checkText.
  ///
  /// In en, this message translates to:
  /// **'Check the text'**
  String get checkText;

  /// No description provided for @placesToCheck.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, one{1 place to check} other{{n} places to check}}'**
  String placesToCheck(int n);

  /// No description provided for @allChecked.
  ///
  /// In en, this message translates to:
  /// **'Everything is checked'**
  String get allChecked;

  /// No description provided for @startChecking.
  ///
  /// In en, this message translates to:
  /// **'Start checking'**
  String get startChecking;

  /// No description provided for @addToDocuments.
  ///
  /// In en, this message translates to:
  /// **'Add to documents'**
  String get addToDocuments;

  /// No description provided for @comparePhoto.
  ///
  /// In en, this message translates to:
  /// **'Compare with the photo'**
  String get comparePhoto;

  /// No description provided for @wordRight.
  ///
  /// In en, this message translates to:
  /// **'Right'**
  String get wordRight;

  /// No description provided for @later.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get later;

  /// No description provided for @nameOfScan.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get nameOfScan;

  /// No description provided for @scanOf.
  ///
  /// In en, this message translates to:
  /// **'Scan {date}'**
  String scanOf(String date);

  /// No description provided for @addUnchecked.
  ///
  /// In en, this message translates to:
  /// **'Add without checking?'**
  String get addUnchecked;

  /// No description provided for @addUncheckedText.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, one{1 place is not checked.} other{{n} places are not checked.}} Sources that use them will say so.'**
  String addUncheckedText(int n);

  /// No description provided for @keepChecking.
  ///
  /// In en, this message translates to:
  /// **'Keep checking'**
  String get keepChecking;

  /// No description provided for @addAnyway.
  ///
  /// In en, this message translates to:
  /// **'Add anyway'**
  String get addAnyway;

  /// No description provided for @stopWithoutSaving.
  ///
  /// In en, this message translates to:
  /// **'Stop without saving?'**
  String get stopWithoutSaving;

  /// No description provided for @stopWithoutSavingText.
  ///
  /// In en, this message translates to:
  /// **'These pages and your corrections are not saved yet.'**
  String get stopWithoutSavingText;

  /// No description provided for @stop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stop;

  /// No description provided for @arabicTable.
  ///
  /// In en, this message translates to:
  /// **'This page looks like a table. Arabic tables are often read wrong, so compare every number with the photo.'**
  String get arabicTable;

  /// No description provided for @nextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get nextPage;

  /// No description provided for @previousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get previousPage;

  /// No description provided for @losingUnfinished.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, one{1 document is} other{{n} documents are}} not finished and will be lost.'**
  String losingUnfinished(int n);

  /// No description provided for @losingScans.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, one{The photos of 1 scan are} other{The photos of {n} scans are}} only on this phone and will be deleted. The text stays.'**
  String losingScans(int n);

  /// No description provided for @share.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get share;

  /// No description provided for @picture.
  ///
  /// In en, this message translates to:
  /// **'Picture'**
  String get picture;

  /// No description provided for @sources.
  ///
  /// In en, this message translates to:
  /// **'Sources'**
  String get sources;

  /// No description provided for @tooLongForPicture.
  ///
  /// In en, this message translates to:
  /// **'This answer is too long for one picture. Choose PDF or text.'**
  String get tooLongForPicture;

  /// No description provided for @andMoreSources.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, one{and 1 more source} other{and {n} more sources}}'**
  String andMoreSources(int n);
}

class _L10nDelegate extends LocalizationsDelegate<L10n> {
  const _L10nDelegate();

  @override
  Future<L10n> load(Locale locale) {
    return SynchronousFuture<L10n>(lookupL10n(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['ar', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_L10nDelegate old) => false;
}

L10n lookupL10n(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return L10nAr();
    case 'en':
      return L10nEn();
  }

  throw FlutterError(
    'L10n.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
