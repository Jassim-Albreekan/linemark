import 'dart:convert';

import 'package:aia_app_ui/Providers/secrets.dart';
import 'package:http/http.dart' as http;

class OpenAIService {
  final List<Map<String, String>> messages = [];
  // final List<String> imageKeywords = [
  //   // Basic image requests
  //   'generate image', 'create image', 'draw', 'picture of',
  //   'make an image', 'design a', 'create a visual', 'show me',
  //   'generate a picture', 'illustration of', 'dall-e', 'image',

  //   // Additional phrasing variations
  //   'generate a photo', 'create a photo', 'make a photo',
  //   'generate a picture', 'create a picture', 'make a picture',
  //   'generate an illustration', 'create an illustration',
  //   'visualize', 'visualization of', 'visual representation',
  //   'render', 'rendering of', 'create a rendering',
  //   'design an image', 'generate artwork', 'create artwork',
  //   'make art', 'generate art', 'create art',
  //   'photo of', 'picture showing', 'image showing',
  //   'depiction of', 'depict', 'portray', 'portrait of',
  //   'sketch', 'sketch of', 'draw me', 'illustrate',

  //   // Scene-specific requests
  //   'scene of', 'scene showing', 'landscape of', 'scenery with',
  //   'photograph of', 'photograph showing', 'photo showing',
  //   'graphic of', 'graphic showing', 'graphics design',

  //   // Style-specific requests
  //   'painting of', 'painting style', 'painting showing',
  //   'drawing of', 'drawing showing', 'cartoon of',
  //   'digital art of', 'pixel art of', 'anime style',

  //   // Intent phrases
  //   'i want to see', 'can i see', 'i need an image',
  //   'i would like to see', 'i wish to see',
  //   'generate for me', 'create for me', 'make for me',
  //   'visualize for me', 'show an image of', 'display an image',

  //   // All the keywords from the previous list...
  //   'can you show', 'could you show', 'would you show',
  //   'how would it look', 'what does it look like',
  // ];

  Future<String> isArtPromptAPI(String prompt) async {
    try {
      final res = await http.post(
        Uri.parse('https://api.openai.com/v1/chat/completions'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $openAIAPIKey',
        },
        body: jsonEncode({
          "model": "gpt-4o",
          "messages": [
            {
              // {'role': 'system', 'content': 'You are a helpful assistant.'},
              // {'role': 'user', 'content': 'What is the capital of France?'},
              'role': 'user',
              'content':
                  // 'hello!',
                  'Does this message want to generate an AI picture, image, art or anything similar? $prompt . Simply answer with a yes or no.',
            },
          ],
          "temperature": 0.7,
        }),
      );
      print(res.body);
      // String promptLower = prompt.toLowerCase();
      // bool isImageRequest = imageKeywords.any(
      //   (keyword) => promptLower.contains(keyword),
      // );
      // // For more complex pattern matching that can't be done with simple contains
      // RegExp complexPatterns = RegExp(
      //   r'how would .* look|what does .* look like|show me .* of|visualize .* for me',
      //   caseSensitive: false,
      // );
      if (res.statusCode == 200) {
        String content =
            jsonDecode(res.body)['choices'][0]['message']['content'];
        content = content.trim();

        // if (isImageRequest || complexPatterns.hasMatch(promptLower)) {
        //   return await dallEAPI(prompt);
        // } else {
        //   return await chatGPTAPI(prompt);
        // }

        switch (content) {
          case 'Yes':
          case 'yes':
          case 'Yes.':
          case 'yes.':
            // case 'YES':
            final res = await dallEAPI(prompt);
            return res;
          default:
            final res = await chatGPTAPI(prompt);
            return res;
        }
      }
      return 'An internal error occurred';
    } catch (e) {
      print("Error in processPrompt: ${e.toString()}");
      return "Sorry, I encountered an error processing your request.";
    }
  }

  Future<String> chatGPTAPI(String prompt) async {
    messages.add({'role': 'user', 'content': prompt});
    try {
      final res = await http.post(
        Uri.parse('https://api.openai.com/v1/chat/completions'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $openAIAPIKey',
        },
        body: jsonEncode({"model": "gpt-4o", "messages": messages}),
      );

      if (res.statusCode == 200) {
        String content =
            jsonDecode(res.body)['choices'][0]['message']['content'];
        content = content.trim();

        messages.add({'role': 'assistant', 'content': content});
        return content;
      }
      return 'An internal error occurred';
    } catch (e) {
      return e.toString();
    }
  }

  Future<String> dallEAPI(String prompt) async {
    messages.add({'role': 'user', 'content': prompt});
    try {
      final res = await http.post(
        Uri.parse('https://api.openai.com/v1/images/generations'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $openAIAPIKey',
        },
        body: jsonEncode({'prompt': prompt, 'n': 1}),
      );

      if (res.statusCode == 200) {
        String imageUrl = jsonDecode(res.body)['data'][0]['url'];
        imageUrl = imageUrl.trim();

        messages.add({'role': 'assistant', 'content': imageUrl});
        return imageUrl;
      }
      return 'An internal error occurred';
    } catch (e) {
      return e.toString();
    }
  }
}
