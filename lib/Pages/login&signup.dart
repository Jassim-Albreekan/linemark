// login_screen.dart
import 'package:aia_app_ui/Pages/chat_screen.dart';
import 'package:aia_app_ui/Pages/email_ver.dart';
import 'package:aia_app_ui/Providers/chats_model.dart';
import 'package:aia_app_ui/Providers/message_model.dart';
// import 'package:aia_app_ui/Providers/openai_service.dart';
import 'package:aia_app_ui/Providers/user_model.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:regexed_validator/regexed_validator.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter_facebook_auth/flutter_facebook_auth.dart';
import 'package:uuid/uuid.dart';

// LoginScreen implemented as a StatefulWidget
class LoginAndSignupScreen extends StatefulWidget {
  const LoginAndSignupScreen({Key? key}) : super(key: key);

  // final String chatId;

  @override
  State<LoginAndSignupScreen> createState() => _LoginAndSignupScreenState();
}

class _LoginAndSignupScreenState extends State<LoginAndSignupScreen> {
  // Controllers for text fields

  final TextEditingController _userEmailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _passwordController2 = TextEditingController();
  final GoogleSignIn googleSignIn = GoogleSignIn();
  final _auth = FirebaseAuth.instance;
  final _formKey = GlobalKey<FormState>();
  final String currentChatId = Uuid().v1();

  bool isLogin = true,
      isLoading = false,
      googleLogin = false,
      faceBookLogin = false,
      appleLogin = false;

  String _userEmail = '',
      _userPassword = '',
      _userPasswordChker = '',
      _userName = '';
  // _userName = '';
  // _userId = '';

  void _logInOrSignUPValidation(BuildContext ctx) async {
    final isValid = _formKey.currentState?.validate();
    FocusScope.of(context).unfocus();
    if (!isValid! && !isLogin) {
      ScaffoldMessenger.of(context).showMaterialBanner(
        MaterialBanner(
          padding: const EdgeInsets.all(10),
          content: const Text(
            'Incorrect info...',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          leading: const Icon(
            Icons.error_outline,
            color: Colors.white,
            size: 30,
          ),
          elevation: 5,
          backgroundColor: Theme.of(context).colorScheme.secondary,
          actions: [
            TextButton(
              onPressed: () {
                // Timer.periodic(const Duration(seconds:3), (timer){
                ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
                // });
              },
              child: const Icon(
                Icons.expand_less,
                color: Colors.white,
                size: 40,
              ),
            ),
          ],
        ),
      );
      Future.delayed(const Duration(seconds: 3), () {
        ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
      });
    }
    if (isValid) {
      _formKey.currentState?.save();
      setState(() {
        isLoading = true;
      });
      UserCredential authresult;
      try {
        if (isLogin) {
          authresult = await _auth.signInWithEmailAndPassword(
            email: _userEmail,
            password: _userPassword,
          );
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (context) => ChatScreen()),
            (route) => false,
          );
        } else {
          authresult = await _auth.createUserWithEmailAndPassword(
            email: _userEmail,
            password: _userPassword,
          );
          print('1');

          var user = UserModel(
            userEmail: _userEmail,
            userId: _auth.currentUser!.uid,
            userName: _userEmail.substring(0, 5),
          );
          await FirebaseFirestore.instance
              .collection('users')
              .doc(authresult.user!.uid)
              .set(user.toMap());
          setState(() {
            isLoading = false;
          });
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (context) => EmailVer()),
            (route) => false,
          );
        }
      } on PlatformException catch (err) {
        var message = 'something went wrong';
        if (err.message != null) {
          message = err.message.toString();
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(
              content: Text(message),
              backgroundColor: Theme.of(ctx).primaryColor,
            ),
          );
        }
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: Theme.of(ctx).primaryColor,
          ),
        );
        setState(() {
          isLoading = false;
        });
      } catch (err) {
        print(err);
        if (err.toString().contains('firebase_auth/invalid-credential')) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(
              content: const Text(
                'Incorrect info...',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              backgroundColor: Theme.of(ctx).primaryColor,
            ),
          );
        } else if (err.toString().contains('[firebase_auth/user-not-found]')) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(
              content: const Text(
                'User is not found',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              backgroundColor: Theme.of(ctx).primaryColor,
            ),
          );
        } else if (err.toString().contains('[firebase_auth/wrong-password]')) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(
              content: const Text(
                'Wrong password',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              backgroundColor: Theme.of(ctx).primaryColor,
            ),
          );
        } else if (err.toString().contains(
          '[firebase_auth/email-already-in-use]',
        )) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(
              content: const Text(
                'This email already have an account',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              backgroundColor: Theme.of(ctx).primaryColor,
            ),
          );
        } else if (err.toString().contains('[firebase_auth/invalid-email]')) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(
              content: const Text(
                'Please make sure your email is correct',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              backgroundColor: Theme.of(ctx).colorScheme.secondary,
            ),
          );
        } else if (err.toString().contains(
          "[firebase_auth/too-many-requests]",
        )) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(
              content: const Text(
                'Too many request try again after 1 minutes',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              backgroundColor: Theme.of(ctx).primaryColor,
            ),
          );
        } else if (err.toString().contains(
          "[firebase_auth/network-request-failed]",
        )) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(
              content: const Text(
                'Make sure you are connected to the internet',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              backgroundColor: Theme.of(ctx).primaryColor,
            ),
          );
        }

        if (mounted) {
          setState(() {
            isLoading = false;
          });
        }
      }
    }
  }

  void _googleSign() async {
    final GoogleSignInAccount? googleSignInAccount = await googleSignIn
        .signIn();
    UserCredential authresult;
    int counter = 0;
    if (mounted) {
      setState(() {
        isLoading = true;
        googleLogin = true;
      });
    }
    try {
      if (googleSignInAccount != null) {
        final GoogleSignInAuthentication googleSignInAuthentication =
            await googleSignInAccount.authentication;
        final AuthCredential credential = GoogleAuthProvider.credential(
          idToken: googleSignInAuthentication.idToken,
          accessToken: googleSignInAuthentication.accessToken,
        );
        authresult = await _auth.signInWithCredential(credential);
        if (counter == 0) {
          User? user = authresult.user;
          _userEmail = user!.email.toString();
          _userName = user.displayName.toString();

          _auth.currentUser!.updateDisplayName(_userName);
          // print('user info: $user');

          var user2 = UserModel(
            userEmail: _userEmail,
            userId: _auth.currentUser!.uid,
            userName: _userEmail.substring(0, 5),
          );

          await FirebaseFirestore.instance
              .collection('users')
              .doc(authresult.user!.uid)
              .set(user2.toMap());
          // print('3');
          final messageId = Uuid().v4();
          final timeNow = DateTime.now();
          var chat = Chats(
            chatId: currentChatId,
            chatTitle: 'First chat',
            lastmessageTime: timeNow,
          );
          await FirebaseFirestore.instance
              .collection('users')
              .doc(authresult.user!.uid)
              .collection('chats')
              .doc(currentChatId)
              .set(chat.toMap());

          var message = Message(
            messageId: messageId,
            message: 'Welcome to the new Chat, how can I help you',
            sentTime: timeNow,
            isSentByMe: false,
          );
          await FirebaseFirestore.instance
              .collection('users')
              .doc(authresult.user!.uid)
              .collection('chats')
              .doc(currentChatId)
              .collection('messages')
              .doc(messageId)
              .set(message.toMap());
          setState(() {
            isLoading = false;
          });
        }
      }
    } on FirebaseAuthException catch (error) {
      var message = error.message ?? 'Sign in canceled';
      if (error.message != null) {
        message = error.message.toString();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Theme.of(context).primaryColor,
        ),
      );
    } on PlatformException catch (error) {
      var message = error.message ?? 'Sign in canceled';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Theme.of(context).primaryColor,
        ),
      );
    } catch (error) {
      var message = 'An error occurred';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Theme.of(context).primaryColor,
        ),
      );
    }
    if (mounted) {
      setState(() {
        isLoading = false;
        googleLogin = false;
      });
    }
  }

  Future<UserCredential?> _facebookLoginAuth() async {
    // Trigger the sign-in flow
    final LoginResult result = await FacebookAuth.instance.login(
      permissions: ['email', 'public_profile'],
      // loginBehavior: LoginBehavior.webOnly,
    );
    if (result.status == LoginStatus.success) {
      // Create a credential from the access token

      final OAuthCredential credential = FacebookAuthProvider.credential(
        result.accessToken!.tokenString,
      );

      // Once signed in, return the UserCredential
      return await FirebaseAuth.instance.signInWithCredential(credential);
    } else {
      throw Exception("Facebook login failed: ${result.message}");
    }
  }

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    // Clean up controllers when the widget is disposed
    super.dispose();
    _userEmailController.dispose();
    _passwordController.dispose();
    _passwordController2.dispose();

    isLogin = false;

    // _emailController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              image: DecorationImage(
                image: AssetImage('assets/images/background2.jpg'),
                fit: BoxFit.cover,
                alignment: Alignment.center,
              ),
            ),
          ),
          SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 26.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: MediaQuery.of(context).size.height * 0.08),

                  // Logo and welcome text
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Welcome text
                            Text(
                              'Welcome to',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 30,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                            // AIA AI text in teal color
                            Text(
                              'AIA AI',
                              style: TextStyle(
                                color: Color(0xFF00E0C6), // Teal color
                                fontSize: 40,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // PP Logo
                      Container(
                        height: 70,
                        width: 70,
                        decoration: BoxDecoration(
                          image: DecorationImage(
                            image: AssetImage('assets/images/logo 1.png'),
                            fit: BoxFit.cover,
                            alignment: Alignment.center,
                          ),
                        ),
                      ),
                    ],
                  ),

                  // const Spacer(flex: 1),
                  SizedBox(height: 40),

                  // Login / Sing up form section
                  Form(
                    key: _formKey,
                    child: Center(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          return SingleChildScrollView(
                            physics: const NeverScrollableScrollPhysics(),
                            child: AnimatedContainer(
                              // key: ValueKey('myAnimatedContainer'),
                              clipBehavior: Clip.none,
                              // constraints: BoxConstraints(
                              //   minHeight:
                              //       MediaQuery.of(context).size.width * 0.40,
                              //   maxHeight:
                              //       isLogin
                              //           ? MediaQuery.of(context).size.height *
                              //               0.40
                              //           : MediaQuery.of(context).size.height *
                              //               0.50,
                              // ),
                              duration: Duration(milliseconds: 500),
                              curve: Curves.linear,
                              width: MediaQuery.of(context).size.width * 0.95,
                              height: isLogin
                                  ? MediaQuery.of(context).size.height * 0.45
                                  : MediaQuery.of(context).size.height * 0.47,
                              // decoration: BoxDecoration(color: Colors.green),
                              child: isLogin
                                  ? Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'Log into your account',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 25,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        SizedBox(height: 25),
                                        TextFormField(
                                          controller: _userEmailController,
                                          key: const ValueKey('email'),
                                          textCapitalization:
                                              TextCapitalization.none,
                                          keyboardType:
                                              TextInputType.emailAddress,

                                          decoration: InputDecoration(
                                            // labelText: 'Eamil Address',
                                            hintText:
                                                'Enter your email address...',
                                            filled: true,
                                            fillColor: Color.fromRGBO(
                                              255,
                                              255,
                                              255,
                                              0.3,
                                            ),
                                            border: InputBorder.none,
                                            hintStyle: TextStyle(
                                              color: Colors.white,
                                            ),
                                            contentPadding:
                                                EdgeInsets.symmetric(
                                                  horizontal: 16,
                                                  vertical: 14,
                                                ),
                                            errorStyle: TextStyle(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.secondary,
                                              fontSize: 14.0,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          style: TextStyle(color: Colors.white),
                                          validator: (value) {
                                            if (value!.length <= 3 ||
                                                !value.contains("@") ||
                                                !validator.email(value)) {
                                              return 'Please write a correct email';
                                            }
                                            return null;
                                          },

                                          onSaved: (value) {
                                            _userEmail = value!;
                                          },
                                        ),
                                        SizedBox(height: 20),
                                        TextFormField(
                                          controller: _passwordController,
                                          key: ValueKey('password'),
                                          textCapitalization:
                                              TextCapitalization.none,
                                          keyboardType:
                                              TextInputType.visiblePassword,
                                          obscureText: true,
                                          decoration: InputDecoration(
                                            // labelText: 'Eamil Address',
                                            hintText: 'Enter your password...',
                                            filled: true,
                                            fillColor: Color.fromRGBO(
                                              255,
                                              255,
                                              255,
                                              0.3,
                                            ),
                                            border: InputBorder.none,
                                            hintStyle: TextStyle(
                                              color: Colors.white,
                                            ),
                                            contentPadding:
                                                EdgeInsets.symmetric(
                                                  horizontal: 16,
                                                  vertical: 14,
                                                ),
                                            errorStyle: TextStyle(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.secondary,
                                              fontSize: 14.0,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          style: TextStyle(color: Colors.white),
                                          validator: (value) {
                                            if (value == null ||
                                                value.isEmpty) {
                                              return 'Please enter a password';
                                            }
                                            if (value.length < 6) {
                                              return 'Password must be at least 6 characters';
                                            }
                                            return null;
                                          },
                                          onSaved: (value) {
                                            _userPassword = value!;
                                          },
                                        ),
                                        SizedBox(
                                          height:
                                              MediaQuery.of(
                                                context,
                                              ).size.height *
                                              0.04,
                                        ),
                                        InkWell(
                                          onTap: () {
                                            print('longin');
                                            _logInOrSignUPValidation(context);
                                            // Navigator.of(context).push(
                                            //   MaterialPageRoute(
                                            //     builder: (context) => const EmailVer(),
                                            //   ),
                                            // );
                                          },
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 24.0,
                                              vertical: 12.0,
                                            ),
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                colors: <Color>[
                                                  Colors.tealAccent.shade400,
                                                  Colors.tealAccent.shade700,
                                                ],
                                                begin: Alignment.centerLeft,
                                                end: Alignment.centerRight,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8.0),
                                            ),
                                            child: isLoading
                                                ? CircularProgressIndicator(
                                                    color: Colors.white,
                                                  )
                                                : Text(
                                                    'Log In',
                                                    style: TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 16.0,
                                                    ),
                                                  ),
                                          ),
                                        ),
                                      ],
                                    )
                                  : Column(
                                      children: [
                                        Text(
                                          'Create a new account',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 25,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        SizedBox(height: 25),
                                        TextFormField(
                                          controller: _userEmailController,
                                          key: ValueKey('email'),
                                          textCapitalization:
                                              TextCapitalization.none,
                                          keyboardType:
                                              TextInputType.emailAddress,
                                          decoration: InputDecoration(
                                            // labelText: 'Eamil Address',
                                            hintText:
                                                'Enter your email address...',
                                            filled: true,
                                            fillColor: Color.fromRGBO(
                                              255,
                                              255,
                                              255,
                                              0.3,
                                            ),
                                            border: InputBorder.none,
                                            hintStyle: TextStyle(
                                              color: Colors.white,
                                            ),
                                            contentPadding:
                                                EdgeInsets.symmetric(
                                                  horizontal: 16,
                                                  vertical: 14,
                                                ),
                                            errorStyle: TextStyle(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.secondary,
                                              fontSize: 14.0,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          style: TextStyle(color: Colors.white),
                                          validator: (value) {
                                            if (value!.length <= 3 ||
                                                !value.contains("@") ||
                                                !validator.email(value)) {
                                              return 'Please write a correct email';
                                            }
                                            return null;
                                          },

                                          onSaved: (value) {
                                            _userEmail = value!;
                                          },
                                        ),
                                        SizedBox(height: 20),
                                        TextFormField(
                                          controller: _passwordController,
                                          key: ValueKey('password'),
                                          textCapitalization:
                                              TextCapitalization.none,
                                          keyboardType:
                                              TextInputType.visiblePassword,
                                          obscureText: true,
                                          decoration: InputDecoration(
                                            // labelText: 'Eamil Address',
                                            hintText: 'Enter your password...',
                                            filled: true,
                                            fillColor: Color.fromRGBO(
                                              255,
                                              255,
                                              255,
                                              0.3,
                                            ),
                                            border: InputBorder.none,
                                            hintStyle: TextStyle(
                                              color: Colors.white,
                                            ),
                                            contentPadding:
                                                EdgeInsets.symmetric(
                                                  horizontal: 16,
                                                  vertical: 14,
                                                ),
                                            errorStyle: TextStyle(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.secondary,
                                              fontSize: 14.0,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          style: TextStyle(color: Colors.white),
                                          validator: (value) {
                                            if (value == null ||
                                                value.isEmpty) {
                                              return 'Please enter a password';
                                            }
                                            if (value.length < 6) {
                                              return 'Password must be at least 6 characters';
                                            }
                                            return null;
                                          },
                                          onSaved: (value) {
                                            // setState(() {
                                            //   _userPassword = value!;
                                            // });
                                            _userPassword = value!;
                                          },
                                        ),
                                        SizedBox(height: 20),
                                        TextFormField(
                                          controller: _passwordController2,
                                          key: ValueKey('password2'),
                                          textCapitalization:
                                              TextCapitalization.none,
                                          keyboardType:
                                              TextInputType.visiblePassword,
                                          obscureText: true,
                                          decoration: InputDecoration(
                                            // labelText: 'Eamil Address',
                                            hintText:
                                                'Enter your password again...',
                                            filled: true,
                                            fillColor: Color.fromRGBO(
                                              255,
                                              255,
                                              255,
                                              0.3,
                                            ),
                                            border: InputBorder.none,
                                            hintStyle: TextStyle(
                                              color: Colors.white,
                                            ),
                                            contentPadding:
                                                EdgeInsets.symmetric(
                                                  horizontal: 16,
                                                  vertical: 14,
                                                ),
                                            errorStyle: TextStyle(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.secondary,
                                              fontSize: 14.0,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          style: TextStyle(color: Colors.white),
                                          onSaved: (value) {
                                            _userPasswordChker = value
                                                .toString();
                                          },
                                          validator: (value) {
                                            // _userPasswordChker = value
                                            //     .toString();
                                            if (value == null ||
                                                value.isEmpty) {
                                              return 'Please confirm your password';
                                            }
                                            if (value !=
                                                _passwordController.text) {
                                              return 'Passwords do not match';
                                            }
                                            return null;
                                          },
                                        ),
                                        SizedBox(
                                          height:
                                              MediaQuery.of(
                                                context,
                                              ).size.height *
                                              0.04,
                                        ),
                                        InkWell(
                                          onTap: () {
                                            print(
                                              'Sign up ${_userPassword.toString()} ${_userPasswordChker.toString()}',
                                            );

                                            _logInOrSignUPValidation(context);
                                          },
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 24.0,
                                              vertical: 12.0,
                                            ),
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                colors: <Color>[
                                                  Colors.tealAccent.shade400,
                                                  Colors.tealAccent.shade700,
                                                ],
                                                begin: Alignment.centerLeft,
                                                end: Alignment.centerRight,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8.0),
                                            ),
                                            child: isLoading
                                                ? CircularProgressIndicator(
                                                    color: Colors.white,
                                                  )
                                                : Text(
                                                    'Sgin Up',
                                                    style: TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 16.0,
                                                    ),
                                                  ),
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                  // const Spacer(flex: 1),
                  // SizedBox(height: MediaQuery.of(context).size.height * 0.005),
                  // Social media login and signup section
                  AnimatedContainer(
                    // key: ValueKey('myAnimatedContainer2'),
                    duration: Duration(milliseconds: 500),
                    width: double.infinity,
                    height: isLogin ? 200 : 190,
                    curve: Curves.fastLinearToSlowEaseIn,
                    // color: Colors.red,
                    padding: EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Social login row
                        isLogin
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Text(
                                    'Or Login with',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 25,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  SizedBox(
                                    height:
                                        MediaQuery.of(context).size.height *
                                        0.02,
                                  ),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceEvenly,
                                    children: [
                                      GestureDetector(
                                        onTap: () => _facebookLoginAuth(),
                                        child: Container(
                                          width: 60,
                                          height: 60,
                                          decoration: BoxDecoration(
                                            color: Color.fromRGBO(
                                              255,
                                              255,
                                              255,
                                              0.4,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              15,
                                            ),
                                          ),
                                          child: Center(
                                            child: Image.asset(
                                              'assets/icons/facebook.png',
                                              width: 40,
                                              height: 40,
                                            ),
                                          ),
                                        ),
                                      ),
                                      GestureDetector(
                                        onTap: () => _googleSign(),
                                        child: Container(
                                          width: 60,
                                          height: 60,
                                          decoration: BoxDecoration(
                                            color: Color.fromRGBO(
                                              255,
                                              255,
                                              255,
                                              0.4,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              15,
                                            ),
                                          ),
                                          child: Center(
                                            child: Image.asset(
                                              'assets/icons/google.png',
                                              width: 40,
                                              height: 40,
                                            ),
                                          ),
                                        ),
                                      ),
                                      // GestureDetector(
                                      //   child: Container(
                                      //     width: 60,
                                      //     height: 60,
                                      //     decoration: BoxDecoration(
                                      //       color: Color.fromRGBO(
                                      //         255,
                                      //         255,
                                      //         255,
                                      //         0.4,
                                      //       ),
                                      //       borderRadius: BorderRadius.circular(
                                      //         15,
                                      //       ),
                                      //     ),
                                      //     child: Center(
                                      //       child: Image.asset(
                                      //         'assets/icons/apple.png',
                                      //         width: 40,
                                      //         height: 40,
                                      //       ),
                                      //     ),
                                      //   ),
                                      // ),
                                    ],
                                  ),
                                ],
                              )
                            : const SizedBox.shrink(),

                        SizedBox(
                          height: MediaQuery.of(context).size.height * 0.03,
                        ),

                        // Sign up text
                        Spacer(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              isLogin
                                  ? "Don't have an account? "
                                  : "Already have an account? ",
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                              ),
                            ),
                            GestureDetector(
                              onTap: () {
                                setState(() {
                                  isLogin = !isLogin;
                                });
                              },
                              child: Text(
                                isLogin ? "Sign up here" : "Sign in here",
                                style: TextStyle(
                                  color: Color(0xFF00E0C6), // Teal color
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  decoration: TextDecoration.underline,
                                  decorationColor: Color(0xFF00E0C6),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 60),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
