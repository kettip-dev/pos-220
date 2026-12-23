import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The store's green "a" logo. [inverted] draws it white-on-transparent
/// with a green letter, for use on a green background.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 72, this.inverted = false});
  final double size;
  final bool inverted;

  static const _circle =
      'M120.665 0 L120.665 0 C187.306 0 241.33 54.024 241.33 120.665 L241.33 120.665 C241.33 187.306 187.306 241.33 120.665 241.33 L120.665 241.33 C54.024 241.33 0 187.306 0 120.665 L0 120.665 C0 54.024 54.024 0 120.665 0 Z';
  static const _letter =
      'M29.722 120.5 C29.722 70.507 70.507 29.722 120.829 29.722 C170.823 29.722 211.608 70.507 211.608 120.5 L211.608 165.508 C201.729 185.431 185.497 201.644 165.561 211.499 L165.561 191.216 C155.365 203.385 139.248 211.608 120.829 211.608 C70.507 211.608 29.722 170.823 29.722 120.5 Z M75.769 120.5 C75.769 145.497 95.832 165.561 120.829 165.561 C145.497 165.561 165.561 145.497 165.561 120.5 C165.561 95.832 145.497 75.769 120.829 75.769 C95.832 75.769 75.769 95.832 75.769 120.5 Z';

  @override
  Widget build(BuildContext context) {
    final bg = inverted ? '#ffffff' : '#44a13d';
    final fg = inverted ? '#44a13d' : '#ffffff';
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 241.33 241.33">'
      '<path d="$_circle" fill="$bg"/><path d="$_letter" fill="$fg"/></svg>',
      width: size,
      height: size,
    );
  }
}
