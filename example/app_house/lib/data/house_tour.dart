/// The bundled tour is a slideshow of public-domain house photos. Each photo
/// stays on screen for [tourSlideSeconds], in this order.
///
/// The app uses this list only to caption results from the bundled tour.
/// Search itself runs on the visual index and never reads these labels.
const tourClipId = 'house_styles_tour';
const tourSlideSeconds = 4;
const tourStyles = [
  'A-frame',
  'Red brick',
  'Modern, flat roof',
  'Thatched cottage',
  'White Victorian, porch',
  'Log cabin',
  'Spanish tile roof',
  'Craftsman bungalow',
  'Mid-century modern',
  'Gasshō-zukuri farmhouse',
  'Tudor Revival',
  'Victorian, wraparound porch',
];

/// Ready-made searches shown under the search box.
const exampleQueries = [
  'house with triangular rooftop',
  'white house with a front porch',
  'red brick house',
  'modern house with a flat roof',
  'log cabin in the woods',
  'cottage with a thatched roof',
];

/// Style on screen at [seconds] into the bundled tour, or null outside it.
String? tourStyleAt(double? seconds) {
  if (seconds == null || !seconds.isFinite || seconds < 0) return null;
  final index = seconds ~/ tourSlideSeconds;
  return index < tourStyles.length ? tourStyles[index] : null;
}
