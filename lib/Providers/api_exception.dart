/// An error the user can read.
class ApiException implements Exception {
  const ApiException(this.code, this.message);
  final String code, message;

  static const offline = ApiException('offline', 'No connection. Check your internet and try again.');

  @override
  String toString() => message;
}

/// Some [pages] of a PDF are only pictures of text. They can be read like a photo.
class PicturePages extends ApiException {
  const PicturePages(this.pages) : super('scanned', 'Some pages of this file are only pictures of text.');
  final List<int> pages;
}
