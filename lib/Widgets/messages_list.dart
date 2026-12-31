import 'package:animated_text_kit/animated_text_kit.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class MessagesList extends StatefulWidget {
  const MessagesList({
    Key? key,
    // required this.message,
    // required this.messageId,
    // required this.sentTime,
    // required this.isSentByMe,
    required this.userId,
    required this.chatId,
  }) : super(key: key);

  final String userId, chatId;
  // final bool isSentByMe;

  @override
  State<MessagesList> createState() => _MessagesListState();
}

class _MessagesListState extends State<MessagesList> {
  final AnimatedTextController _animatedTextController =
      AnimatedTextController();
  late final Stream<QuerySnapshot> _messagesStream;

  @override
  void initState() {
    super.initState();
    // _initializeStream();
  }

  // void _initializeStream() {
  //   _messagesStream = FirebaseFirestore.instance
  //       .collection('users')
  //       .doc(widget.userId)
  //       .collection('chats')
  //       .doc(widget.chatId)
  //       .collection('messages')
  //       .orderBy('sentTime', descending: true)
  //       // .snapshots();
  //       .snapshots(includeMetadataChanges: false);
  // }

  @override
  void dispose() {
    // TODO: implement dispose
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(widget.userId)
          .collection('chats')
          .doc(widget.chatId)
          .collection('messages')
          .orderBy('sentTime', descending: true)
          .limit(1)
          // .snapshots();
          .snapshots(includeMetadataChanges: false),
      builder: (context, AsyncSnapshot<QuerySnapshot> snapshot) {
        if (snapshot.hasError) {
          return Text(
            'Error: ${snapshot.error}',
            style: const TextStyle(color: Colors.white),
          );
        } else if (snapshot.connectionState == ConnectionState.waiting) {
          return const CircularProgressIndicator();
        } else if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return const Text('No data', style: TextStyle(color: Colors.white));
        } else {
          final messages = snapshot.data!.docs;

          return ListView.builder(
            key: ValueKey(widget.userId),
            physics: const BouncingScrollPhysics(),
            reverse: true, // For chat-like reverse scrolling
            itemCount: messages.length,
            itemBuilder: (context, index) {
              final message = messages[index].data() as Map<String, dynamic>;
              return ListTile(
                leading: Text(
                  message['isSentByMe'].toString(),
                  style: const TextStyle(color: Colors.white),
                ),
                title: Text(
                  message['message'],
                  style: const TextStyle(color: Colors.white),
                ),
                subtitle: Text(
                  message['messageId'],
                  style: const TextStyle(color: Colors.white),
                ),
              );
            },
          );
        }
      },
    );
    // Expanded(
    //   child: ListView.builder(
    //     itemCount: snapshot.data.docs.length,
    //     itemBuilder: (context, index) {
    //       return widget.isSentByMe
    //           ? SingleChildScrollView(
    //             physics: BouncingScrollPhysics(),
    //             padding: const EdgeInsets.all(25.0),
    //             child: Container(
    //               // color: Colors.red,
    //               margin: EdgeInsets.all(10),
    //               padding: EdgeInsets.all(25),
    //               // height: MediaQuery.of(context).size.height,
    //               child: Text(
    //                 widget.message,
    //                 style: TextStyle(color: Colors.white),
    //               ),
    //               // AnimatedTextKit(
    //               //   key: Key(widget.messageId),
    //               //   animatedTexts: [
    //               //     TyperAnimatedText(
    //               //       // widget.message,
    //               //       'test',
    //               //       textStyle: const TextStyle(
    //               //         color: Color(0xFF00E0C6),
    //               //         fontSize: 18,
    //               //         fontWeight: FontWeight.bold,
    //               //         height: 1.5,
    //               //       ),
    //               //       speed: const Duration(milliseconds: 50),
    //               //     ),
    //               //   ],
    //               //   totalRepeatCount: 1,
    //               //   pause: const Duration(milliseconds: 50),
    //               //   displayFullTextOnTap: true,
    //               //   stopPauseOnTap: true,
    //               //   controller: _animatedTextController,
    //               // ),
    //             ),
    //           )
    //           :
    //           Text('sent by aia');
    //     },
    //   ),
    // );
    //       },
    //     );
  }
}
