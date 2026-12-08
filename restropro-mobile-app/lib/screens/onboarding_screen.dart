import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../config/brand_config.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';
import '../services/prefs.dart';
import '../widgets/common.dart';

class _Slide {
  final String light;
  final String bold;
  const _Slide(this.light, this.bold);
}

const _slides = [
  _Slide('Made fresh,\n', 'made for you'),
  _Slide('Order ahead,\n', 'skip the line'),
  _Slide('Pickup or delivery,\n', 'your way'),
];

/// Three full-bleed intro slides, shown once per install.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await AppPrefs.markOnboardingSeen();
    if (mounted) context.go('/');
  }

  /// Background photos: store banner first, then distinct dish photos.
  List<String?> _photos(StoreInitResponse? data) {
    final urls = <String>[];
    if (data != null) {
      if (data.store.bannerUrl != null) urls.add(data.store.bannerUrl!);
      for (final item in data.menuItems) {
        final u = data.resolveImageUrl(item.image);
        if (u != null && !urls.contains(u)) urls.add(u);
        if (urls.length >= _slides.length) break;
      }
    }
    return List.generate(_slides.length, (i) => i < urls.length ? urls[i] : null);
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(storeInitProvider).valueOrNull;
    final brand = Theme.of(context).colorScheme.primary;
    final photos = _photos(data);
    final isLast = _page == _slides.length - 1;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: _controller,
              itemCount: _slides.length,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (_, i) => Stack(
                fit: StackFit.expand,
                children: [
                  NetImage(photos[i], fallbackColor: brand, fallbackIcon: Icons.local_cafe_rounded),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x66000000), Color(0x00000000), Color(0xCC000000)],
                        stops: [0, 0.35, 1],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        BrandMark(name: BrandConfig.appName, size: 26),
                        const SizedBox(width: 8),
                        Text(
                          BrandConfig.appName.toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 40),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (!isLast)
                          TextButton(
                            onPressed: _finish,
                            style: TextButton.styleFrom(foregroundColor: Colors.white70),
                            child: const Text('Skip'),
                          )
                        else
                          const SizedBox(height: 48),
                        Text(
                          '${_page + 1}/${_slides.length}',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 16),
                        ),
                      ],
                    ),
                    const Spacer(),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      layoutBuilder: (current, previous) => Stack(
                        alignment: isLast ? Alignment.center : Alignment.centerLeft,
                        children: [...previous, if (current != null) current],
                      ),
                      child: Text.rich(
                        key: ValueKey(_page),
                        TextSpan(
                          text: _slides[_page].light,
                          style: const TextStyle(fontWeight: FontWeight.w400),
                          children: [
                            TextSpan(
                              text: _slides[_page].bold,
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ],
                        ),
                        textAlign: isLast ? TextAlign.center : TextAlign.start,
                        style: const TextStyle(color: Colors.white, fontSize: 32, height: 1.15),
                      ),
                    ),
                    const SizedBox(height: 28),
                    SizedBox(
                      height: 52,
                      child: isLast
                          ? Center(
                              child: FilledButton(
                                onPressed: _finish,
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 28),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('Order Now'),
                                    SizedBox(width: 8),
                                    Icon(Icons.arrow_forward_rounded, size: 18),
                                  ],
                                ),
                              ),
                            )
                          : Center(child: _Dots(count: _slides.length, index: _page)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  final int count;
  final int index;
  const _Dots({required this.count, required this.index});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(count, (i) {
        final active = i == index;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: active ? 18 : 6,
          height: 6,
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.white54,
            borderRadius: BorderRadius.circular(3),
          ),
        );
      }),
    );
  }
}
