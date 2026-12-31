/// An AI model the user can choose.
class AiModel {
  const AiModel({
    required this.id,
    required this.name,
    required this.note,
    required this.free,
    required this.available,
  });

  /// Saved with every message, and sent to our Firebase function.
  final String id;
  final String name;

  /// Where the user's text goes.
  final String note;
  final bool free, available;

  bool get onPhone => id == 'free';

  String get price => free ? 'Free' : 'Paid';
}

/// If a model can answer now. `ok` is null while the app is still checking.
typedef AiStatus = ({bool? ok, String text});
