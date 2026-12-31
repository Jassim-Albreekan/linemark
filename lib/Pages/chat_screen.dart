import 'package:aia_app_ui/Pages/login&signup.dart';
import 'package:aia_app_ui/Providers/openai_service.dart';
import 'package:aia_app_ui/Widgets/messages_list.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:animated_text_kit/animated_text_kit.dart';
import 'package:uuid/uuid.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({Key? key}) : super(key: key);
  // final String chatId;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final OpenAIService openAIService = OpenAIService();
  final TextEditingController _userChatController = TextEditingController();
  final FirebaseAuth _auth = FirebaseAuth.instance;
  late String chatId;
  AnimationController? _animatedTextController;

  bool isSentByMe = true;
  // bool _isTextButton = true, _isRecordButton = false;
  // bool _speechEnabled = false;
  final speechToText = SpeechToText();
  final flutterTts = FlutterTts();
  String? generatedContent;
  String? generatedImageUrl;
  String lastWords = '';

  // int start = 200, delay = 200;

  // bool _isProcessing = false;
  // String _lastError = '';
  // DateTime? _lastTapTime;

  @override
  void initState() {
    super.initState();
    chatId = getChatId(_auth.currentUser!.uid).toString();
    initSpeechToText();
    initTextToSpeech();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<String?> getChatId(String userId) async {
    try {
      // Query the chats collection
      QuerySnapshot chatSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .collection('chats')
          .limit(1) // Get just one chat - you can modify this logic as needed
          .get();

      // Check if there are any chats
      if (chatSnapshot.docs.isNotEmpty) {
        // Return the ID of the first chat document
        if (mounted) {
          setState(() {
            chatId = chatSnapshot.docs.first.id;
          });
        }

        return chatSnapshot.docs.first.id;
      } else {
        print('No chats found for this user');
        return null;
      }
    } catch (e) {
      print('Error getting chatId: $e');
      return null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    switch (state) {
      case AppLifecycleState.resumed:
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        break;
      default:
        // Handle any unexpected state
        break;
    }
  }

  Future<void> initTextToSpeech() async {
    await flutterTts.setSharedInstance(true);
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> systemSpeak(String content) async {
    await flutterTts.speak(content);
  }

  Future<void> initSpeechToText() async {
    await speechToText.initialize(
      onStatus: (statuse) {
        print('statues is $statuse');
      },
      onError: (error) {
        print('error is $error');
      },
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> startListening() async {
    await speechToText.listen(
      onResult: onSpeechResult,
      listenFor: Duration(seconds: 40),
      pauseFor: Duration(seconds: 5),
    );
    if (mounted) {
      setState(() {});
    }
  }

  /// Manually stop the active speech recognition session
  /// Note that there are also timeouts that each platform enforces
  /// and the SpeechToText plugin supports setting timeouts on the
  /// listen method.
  Future<void> stopListening() async {
    await speechToText.stop();
    if (mounted) {
      setState(() {});
    }
  }

  /// This is the callback that the SpeechToText plugin calls when
  /// the platform returns recognized words.
  void onSpeechResult(SpeechRecognitionResult result) {
    if (mounted) {
      setState(() {
        lastWords = result.recognizedWords;
      });
    }
  }

  Future<void> newChat() async {}

  @override
  void dispose() {
    // TODO: implement dispose
    super.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _userChatController.dispose();
    speechToText.cancel();
    speechToText.stop();
    flutterTts.stop();
  }

  @override
  Widget build(BuildContext context) {
    final fixedMediaQuery = MediaQuery.of(
      context,
    ).copyWith(viewInsets: EdgeInsets.zero);
    return Container(
      // height: 500,
      // width: 500,
      decoration: BoxDecoration(
        image: DecorationImage(
          image: AssetImage('assets/images/background3.jpg'),
          fit: BoxFit.cover,
          alignment: Alignment.center,
        ),
      ),
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        extendBodyBehindAppBar: true,
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          iconTheme: IconThemeData(
            color: Theme.of(context).colorScheme.secondary,
          ),
          actions: [
            IconButton(onPressed: () {}, icon: Icon(Icons.new_label, size: 30)),
          ],
        ),
        drawer: SafeArea(
          child: Drawer(
            backgroundColor: Theme.of(context).primaryColor,
            child: Padding(
              padding: const EdgeInsets.all(15.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      Icon(Icons.history, size: 40, color: Colors.white),
                      Text(
                        'History',
                        style: TextStyle(color: Colors.white, fontSize: 30),
                      ),
                    ],
                  ),
                  Divider(thickness: 2),
                  Spacer(flex: 1),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // IconButton(
                      //   onPressed: () {},
                      //   icon: Icon(Icons.settings),
                      //   color: Colors.white,
                      //   iconSize: 30,
                      // ),
                      IconButton(
                        onPressed: () {
                          try {
                            if (FirebaseAuth.instance.currentUser != null) {
                              FirebaseAuth.instance.signOut();
                              // GoogleSignIn().signOut();
                              Navigator.of(context).pushAndRemoveUntil(
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const LoginAndSignupScreen(),
                                ),
                                (route) => false,
                              );
                            }
                          } catch (err) {
                            print('signout erro $err');
                          }
                        },
                        icon: Icon(Icons.logout),
                        color: Colors.white,
                        iconSize: 30,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        // body: Center(
        //   child: MessagesList(chatId: chatId, userId: _auth.currentUser!.uid),
        // ),
        body: Column(
          // Wrap the body content in a Column
          children: [
            Expanded(
              // Now Expanded works within the Column
              child: speechToText.isNotListening && generatedContent == null
                  ? SizedBox(
                      // color: Colors.red,
                      child: Center(
                        child: Text(
                          textAlign: TextAlign.center,
                          'This is AIA AI, what can I do for you?',
                          style: TextStyle(
                            color: Color(0xFF00E0C6),
                            fontSize: 40,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    )
                  : speechToText.isListening
                  ? Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFF00E0C6),
                      ),
                    )
                  : SingleChildScrollView(
                      physics: BouncingScrollPhysics(),
                      padding: const EdgeInsets.all(25.0),
                      child: Container(
                        // color: Colors.red,
                        margin: EdgeInsets.all(10),
                        padding: EdgeInsets.all(25),
                        // height: MediaQuery.of(context).size.height,
                        child: AnimatedTextKit(
                          key: UniqueKey(),
                          animatedTexts: [
                            TyperAnimatedText(
                              generatedContent.toString(),
                              textStyle: const TextStyle(
                                color: Color(0xFF00E0C6),
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                height: 1.5,
                              ),
                              speed: const Duration(milliseconds: 50),
                            ),
                          ],
                          totalRepeatCount: 1,
                          pause: const Duration(milliseconds: 50),
                          displayFullTextOnTap: true,
                          stopPauseOnTap: true,
                          // controller: _animatedTextController.controller,
                        ),
                        // Text(
                        //   textAlign: TextAlign.justify,
                        //   generatedContent.toString(),
                        //   style: TextStyle(
                        //     color: Color(0xFF00E0C6),
                        //     fontSize: 18,
                        //     fontWeight: FontWeight.bold,
                        //     height: 1.5,
                        //   ),
                        // ),
                      ),
                    ),
            ),
          ],
        ),
        bottomNavigationBar: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize
                .min, // Important for bottomNavigationBar in a Column
            children: [
              // const Spacer(flex: 1),
              Align(
                alignment: Alignment.center,
                child: Container(
                  // duration: Duration(milliseconds: 500),
                  width: double.infinity,
                  height: MediaQuery.of(context).size.height * 0.1,
                  decoration: BoxDecoration(
                    color: Theme.of(context).primaryColor,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(30),
                      topRight: Radius.circular(30),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      SizedBox(
                        width: MediaQuery.of(context).size.width * 0.7,
                        child: TextField(
                          controller: _userChatController,
                          autocorrect: true,
                          enabled: true,
                          textCapitalization: TextCapitalization.sentences,
                          autofocus: false,
                          enableInteractiveSelection: true,
                          keyboardType: TextInputType.multiline,
                          enableSuggestions: true,
                          textInputAction: TextInputAction.newline,
                          maxLines: null,
                          decoration: const InputDecoration(
                            labelText: 'Ask anything...',
                            labelStyle: TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                            ),
                            border: InputBorder.none,
                          ),
                          style: TextStyle(
                            color: Colors
                                .white, // Changes the color of the entered text
                          ),
                          // onTap: () {
                          //   setState(() {
                          //     lastWords = _userChatController.text;
                          //   });
                          // },
                        ),
                      ),
                      GestureDetector(
                        onTap: () async {
                          // await stopListening();
                          await flutterTts.stop();
                          if (await speechToText.hasPermission &&
                              speechToText.isNotListening) {
                            startListening();
                          } else if (speechToText.isListening) {
                            final speech = await openAIService.isArtPromptAPI(
                              lastWords,
                            );
                            if (speech.contains('https')) {
                              generatedImageUrl = speech;
                              generatedContent = null;
                              setState(() {});
                            } else {
                              generatedImageUrl = null;
                              generatedContent = speech;
                              setState(() {});
                              systemSpeak(speech);
                            }
                            Future.delayed(Duration(seconds: 2), () {
                              stopListening();
                            });
                          } else {
                            initSpeechToText();
                            // stopListening();
                          }
                          if (mounted) {
                            setState(() {});
                          }
                          // setState(() {
                          //   _isTextButton = !_isTextButton;
                          // });
                          FocusManager.instance.primaryFocus?.unfocus();
                        },
                        // onTap: () async {
                        //   if (await speechToText.hasPermission &&
                        //       speechToText.isNotListening) {
                        //     await startListening();
                        //     setState(() {
                        //       _isRecordButton = true;
                        //       _isTextButton = false;
                        //     });
                        //   } else if (speechToText.isListening) {
                        //     final speech = await openAIService.isArtPromptAPI(
                        //       lastWords,
                        //     );
                        //     if (speech.contains('https')) {
                        //       generatedImageUrl = speech;
                        //       generatedContent = null;
                        //       setState(() {});
                        //     } else {
                        //       generatedImageUrl = null;
                        //       generatedContent = speech;
                        //       setState(() {});
                        //       await systemSpeak(speech);
                        //     }
                        //     await stopListening();
                        //     setState(() {
                        //       _isRecordButton = false;
                        //       _isTextButton = true;
                        //     });
                        //   } else {
                        //     initSpeechToText();
                        //     setState(() {
                        //       _isRecordButton = false;
                        //       _isTextButton = true;
                        //     });
                        //   }
                        //   // setState(() {
                        //   //   _isRecordButton = !_isRecordButton;
                        //   //   _isTextButton = !_isTextButton;
                        //   // });
                        // },
                        child: AnimatedContainer(
                          duration: Duration(milliseconds: 500),
                          margin: const EdgeInsets.all(8),
                          width: speechToText.isListening ? 40 : 32,
                          height: speechToText.isListening ? 40 : 32,
                          decoration: BoxDecoration(
                            color: speechToText.isListening
                                ? Theme.of(context).colorScheme.secondary
                                : Theme.of(context).primaryColor,
                            borderRadius: BorderRadius.circular(25.0),
                            border: Border.all(
                              color: Colors.grey,
                              width: speechToText.isListening ? 0 : 1.0,
                            ),
                          ),
                          child: Icon(
                            speechToText.isListening ? Icons.stop : Icons.mic,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () async {
                          // await stopListening();
                          await flutterTts.stop();
                          FocusScope.of(context).unfocus();
                          if (_userChatController.text.isNotEmpty) {
                            lastWords = _userChatController.text;
                            final speech = await openAIService.isArtPromptAPI(
                              lastWords,
                            );
                            if (speech.contains('https')) {
                              generatedImageUrl = speech;
                              generatedContent = null;
                              setState(() {});
                            } else {
                              generatedImageUrl = null;
                              generatedContent = speech;
                              setState(() {});
                              systemSpeak(speech);
                            }
                          } else {
                            initSpeechToText();
                            // stopListening();
                          }
                          if (mounted) {
                            setState(() {});
                          }
                          // setState(() {
                          //   _isTextButton = !_isTextButton;
                          // });
                          _userChatController.clear();
                          FocusManager.instance.primaryFocus?.unfocus();
                        },
                        child: AnimatedContainer(
                          duration: Duration(milliseconds: 500),
                          margin: const EdgeInsets.all(8),
                          width: speechToText.isNotListening ? 40 : 32,
                          height: speechToText.isNotListening ? 40 : 32,
                          decoration: BoxDecoration(
                            color: speechToText.isNotListening
                                ? Theme.of(context).colorScheme.secondary
                                : Theme.of(context).primaryColor,
                            borderRadius: BorderRadius.circular(25.0),
                            border: Border.all(
                              color: Colors.grey,
                              width: speechToText.isNotListening ? 0 : 1.0,
                            ),
                          ),
                          child: const Icon(Icons.send, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
