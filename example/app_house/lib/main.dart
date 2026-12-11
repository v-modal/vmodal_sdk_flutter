import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'data/archive_controller.dart';
import 'data/house_tour.dart';
import 'data/search_gateway.dart';
import 'ui/style.dart';
import 'user/developer_access.dart';
import 'user/login_page.dart';
import 'user/user_session_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: paper,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  runApp(const HouseStylesApp());
}

/// Without injected controllers the app signs in with [DeveloperAccess]: a
/// runtime API key instead of Firebase and a credential issuer.
class HouseStylesApp extends StatefulWidget {
  const HouseStylesApp({
    super.key,
    this.controller,
    this.session,
    this.developer,
  });
  final ArchiveController? controller;
  final UserSessionController? session;

  /// Shows the developer key form when the injected [session] uses it.
  final DeveloperAccess? developer;
  @override
  State<HouseStylesApp> createState() => _HouseStylesAppState();
}

class _HouseStylesAppState extends State<HouseStylesApp>
    with WidgetsBindingObserver {
  late final ArchiveController archive;
  late final UserSessionController session;
  DeveloperAccess? developer;
  String? _viewSessionId;
  @override
  void initState() {
    super.initState();
    archive = widget.controller ?? ArchiveController();
    developer =
        widget.developer ?? (widget.session == null ? DeveloperAccess() : null);
    session =
        widget.session ??
        UserSessionController(
          auth: developer!,
          credentials: developer!,
          archive: archive,
        );
    WidgetsBinding.instance.addObserver(this);
    _viewSessionId = session.gateway?.session.sessionId;
    session.addListener(_sessionChanged);
  }

  void _sessionChanged() {
    final id = session.gateway?.session.sessionId;
    if (id == _viewSessionId) return;
    _viewSessionId = id;
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      archive.stopWork();
      archive.invalidateSearch();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    session.removeListener(_sessionChanged);
    if (widget.session == null) session.dispose();
    if (widget.controller == null) archive.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: session,
    builder: (context, _) => MaterialApp(
      key: ValueKey(
        '${session.state}_${session.user?.uid ?? ''}_${session.gateway?.session.sessionId ?? ''}',
      ),
      title: 'House Styles',
      debugShowCheckedModeBanner: false,
      theme: houseTheme(),
      home: session.state == SessionState.ready && session.canRead
          ? LibraryPage(controller: archive, session: session)
          : LoginPage(session: session, developer: developer),
    ),
  );
}

String city(ArchiveClip clip) => clip.location.split(' · ').first;

/// Only the toolbar and overlays blur underlying content. The library itself is flat.
class Frosted extends StatelessWidget {
  const Frosted({
    super.key,
    required this.child,
    this.dark = false,
    this.radius = 0,
  });
  final Widget child;
  final bool dark;
  final double radius;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
      child: ColoredBox(
        color: dark ? const Color(0x99191816) : const Color(0xDDF5F2EC),
        child: child,
      ),
    ),
  );
}

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, this.controller, required this.session});
  final ArchiveController? controller;
  final UserSessionController session;
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  late final ArchiveController archive;
  @override
  void initState() {
    super.initState();
    archive = widget.controller ?? ArchiveController();
  }

  @override
  void dispose() {
    if (widget.controller == null) archive.dispose();
    super.dispose();
  }

  void openSearch() => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => SearchPage(archive: archive)),
  );

  /// Copies a picked MP4 into the owner's archive. Returns true when added.
  Future<bool> importVideo() async {
    if (archive.busy || !widget.session.canWrite) return false;
    final sessionId = widget.session.gateway?.session.sessionId;
    VideoPlayerController? player;
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'MP4 video',
            extensions: ['mp4'],
            mimeTypes: ['video/mp4'],
            uniformTypeIdentifiers: ['public.mpeg-4'],
          ),
        ],
      );
      if (file == null) return false;
      if (!mounted ||
          !widget.session.canWrite ||
          widget.session.gateway?.session.sessionId != sessionId) {
        return false;
      }
      if (await file.length() > 100 * 1024 * 1024) {
        throw const FormatException();
      }
      if (!mounted || widget.session.gateway?.session.sessionId != sessionId) {
        return false;
      }
      player = VideoPlayerController.file(File(file.path));
      await player.initialize().timeout(const Duration(seconds: 15));
      if (!mounted ||
          !widget.session.canWrite ||
          widget.session.gateway?.session.sessionId != sessionId) {
        return false;
      }
      await archive.importFile(
        file.path,
        player.value.duration.inMilliseconds / 1000,
      );
      return mounted && widget.session.gateway?.session.sessionId == sessionId;
    } on Object {
      if (mounted && widget.session.gateway?.session.sessionId == sessionId) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Choose a playable MP4 smaller than 100 MB.'),
          ),
        );
      }
      return false;
    } finally {
      await player?.dispose();
    }
  }

  /// Picks a video, then offers to upload and index it right away.
  Future<void> uploadVideo() async {
    if (!await importVideo() || !mounted) return;
    await prepareArchive(context, archive);
    if (mounted && archive.hasPendingUploads && !archive.busy) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Video added. Prepare it for search when you’re ready.',
          ),
        ),
      );
    }
  }

  void openMenu(String value) {
    if (value == 'profile') {
      showModalBottomSheet<void>(
        context: context,
        builder: (_) => ProfileSheet(session: widget.session),
      );
    }
    if (value == 'history') {
      Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => HistoryPage(archive: archive)),
      );
    }
    if (value == 'storage') {
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => StorageDeletionPage(archive: archive),
        ),
      );
    }
    if (value == 'prepare' && widget.session.canWrite) {
      prepareArchive(context, archive);
    }
  }

  void play(ArchiveClip clip) {
    if (clip.remoteOnly) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This video is in the cloud but is not stored on this device.',
          ),
        ),
      );
    } else {
      showRecording(context, archive, clip);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: archive,
    builder: (context, _) {
      final tour = archive.clips.where((c) => c.id == tourClipId).firstOrNull;
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          extendBody: true,
          body: ListView(
            padding: const EdgeInsets.only(bottom: 112),
            children: [
              LibraryHero(
                tour: tour,
                onPlay: tour == null ? null : () => play(tour),
                menu: PopupMenuButton<String>(
                  key: const Key('library_menu'),
                  tooltip: 'More options',
                  iconColor: Colors.white,
                  onSelected: openMenu,
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'profile',
                      child: Text('Profile'),
                    ),
                    PopupMenuItem(
                      value: 'prepare',
                      enabled: widget.session.canWrite,
                      child: const Text('Prepare videos for search'),
                    ),
                    const PopupMenuItem(
                      value: 'history',
                      child: Text('Sync history'),
                    ),
                    const PopupMenuItem(
                      value: 'storage',
                      child: Text('Storage & deletion'),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      key: const Key('upload_video'),
                      onPressed: archive.busy || !widget.session.canWrite
                          ? null
                          : uploadVideo,
                      icon: const Icon(Icons.file_upload_outlined, size: 20),
                      label: const Text('Upload video'),
                    ),
                    if (archive.busy) ...[
                      const SizedBox(height: 16),
                      WorkStatus(archive: archive),
                    ],
                    if (archive.connected &&
                        !archive.ready &&
                        !archive.busy) ...[
                      const SizedBox(height: 16),
                      NoticeCard(
                        icon: Icons.auto_awesome_outlined,
                        text:
                            'Search needs a visual index first. Prepare uploads '
                            'the videos below and indexes them, which takes a '
                            'minute or two.',
                        action: OutlinedButton(
                          key: const Key('process'),
                          onPressed: widget.session.canWrite
                              ? () => prepareArchive(context, archive)
                              : null,
                          child: const Text('Prepare videos for search'),
                        ),
                      ),
                    ],
                    if (archive.connected &&
                        archive.ready &&
                        archive.clips.any((c) => !c.bundled && !c.uploaded) &&
                        !archive.busy) ...[
                      const SizedBox(height: 16),
                      NoticeCard(
                        icon: Icons.cloud_upload_outlined,
                        text: 'New videos are on this device only.',
                        action: OutlinedButton(
                          onPressed: widget.session.canWrite
                              ? () => prepareArchive(context, archive)
                              : null,
                          child: const Text('Prepare added videos'),
                        ),
                      ),
                    ],
                    if (archive.events.isNotEmpty &&
                        archive.events.first.error) ...[
                      const SizedBox(height: 16),
                      Text(
                        archive.notice,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 32),
                    Row(
                      children: [
                        Expanded(
                          child: Text('YOUR LIBRARY', style: overline()),
                        ),
                        Text(
                          '${archive.clips.length} ${archive.clips.length == 1 ? 'video' : 'videos'}',
                          style: const TextStyle(color: secondary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    for (final clip in archive.clips)
                      VideoRow(clip: clip, onTap: () => play(clip)),
                  ],
                ),
              ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: SearchDock(onTap: archive.ready ? openSearch : null),
            ),
          ),
        ),
      );
    },
  );
}

/// Full-width cover of the bundled tour with the app's headline.
class LibraryHero extends StatelessWidget {
  const LibraryHero({
    super.key,
    required this.tour,
    required this.onPlay,
    required this.menu,
  });
  final ArchiveClip? tour;
  final VoidCallback? onPlay;
  final Widget menu;
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: (size.height * .56).clamp(380.0, 560.0),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (tour != null) ClipPoster(tour!) else const ColoredBox(color: ink),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, .22, .5, 1],
                colors: [
                  Color(0x99000000),
                  Color(0x00000000),
                  Color(0x14000000),
                  Color(0xE6141311),
                ],
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 24,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tour == null
                      ? 'VISUAL SEARCH'
                      : 'THE TOUR · ${timeLabel(tour!.duration)} · ${tourStyles.length} STYLES',
                  style: overline(color: const Color(0xCCFFFFFF)),
                ),
                const SizedBox(height: 10),
                Text(
                  'Find a house style by describing it.',
                  style: display(38, weight: 500, color: Colors.white),
                ),
                if (onPlay != null) ...[
                  const SizedBox(height: 18),
                  Semantics(
                    button: true,
                    label: 'Play the tour',
                    child: InkWell(
                      key: const Key('play_tour'),
                      onTap: onPlay,
                      borderRadius: BorderRadius.circular(30),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: const BoxDecoration(
                                color: paper,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                color: ink,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Text(
                              'Play the tour',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Positioned(
            top: top + 6,
            left: 20,
            right: 4,
            child: Row(
              children: [
                const BrandMark(color: Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'House Styles',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: display(26, weight: 600, color: Colors.white),
                  ),
                ),
                menu,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A short status with one action, on a hairline card.
class NoticeCard extends StatelessWidget {
  const NoticeCard({
    super.key,
    required this.icon,
    required this.text,
    required this.action,
  });
  final IconData icon;
  final String text;
  final Widget action;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: hairline),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: accent, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(color: secondary, height: 1.4),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        action,
      ],
    ),
  );
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.color = accent});
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 23,
    height: 23,
    child: CustomPaint(painter: _BrandPainter(color)),
  );
}

/// The launcher icon's house: a triangular roof over walls and a door.
class _BrandPainter extends CustomPainter {
  _BrandPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(1.5, 11)
        ..lineTo(11.5, 2.5)
        ..lineTo(21.5, 11),
      paint..strokeCap = StrokeCap.square,
    );
    canvas.drawPath(
      Path()
        ..moveTo(4.5, 8.5)
        ..lineTo(4.5, 21)
        ..lineTo(18.5, 21)
        ..lineTo(18.5, 8.5)
        ..moveTo(9.5, 21)
        ..lineTo(9.5, 15)
        ..lineTo(13.5, 15)
        ..lineTo(13.5, 21),
      paint..strokeCap = StrokeCap.butt,
    );
  }

  @override
  bool shouldRepaint(covariant _BrandPainter oldDelegate) =>
      oldDelegate.color != color;
}

class SearchDock extends StatelessWidget {
  const SearchDock({super.key, required this.onTap});
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? .55 : 1,
    child: Material(
      color: ink,
      shape: const StadiumBorder(),
      elevation: 6,
      shadowColor: const Color(0x55191816),
      child: InkWell(
        key: const Key('open_search'),
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 8, 8),
          child: Row(
            children: [
              const Icon(Icons.search, color: paper, size: 22),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Search house styles',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: paper,
                  ),
                ),
              ),
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: accentLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.arrow_forward, color: ink, size: 20),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class VideoRow extends StatelessWidget {
  const VideoRow({super.key, required this.clip, required this.onTap});
  final ArchiveClip clip;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: clip.remoteOnly
        ? '${clip.title}, cloud only, not on this device'
        : 'Play ${clip.title}',
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 116,
                height: 76,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipPoster(clip),
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: TimeBadge(seconds: clip.duration),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    clip.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: display(22, weight: 600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    clip.remoteOnly
                        ? 'Cloud only · Not on this device'
                        : city(clip),
                    style: const TextStyle(fontSize: 13, color: secondary),
                  ),
                ],
              ),
            ),
            Icon(
              clip.remoteOnly
                  ? Icons.cloud_done_outlined
                  : Icons.play_circle_outline,
              color: ink,
              size: 28,
            ),
          ],
        ),
      ),
    ),
  );
}

class ClipPoster extends StatelessWidget {
  const ClipPoster(this.clip, {super.key});
  final ArchiveClip clip;
  @override
  Widget build(BuildContext context) => clip.poster.isNotEmpty
      ? Image.asset(
          clip.poster,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const MissingFrame(),
        )
      : const MissingFrame(icon: Icons.movie_outlined);
}

class MissingFrame extends StatelessWidget {
  const MissingFrame({
    super.key,
    this.icon = Icons.image_not_supported_outlined,
  });
  final IconData icon;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFFE9E3D9),
    child: Center(child: Icon(icon, color: secondary, size: 28)),
  );
}

class TimeBadge extends StatelessWidget {
  const TimeBadge({super.key, required this.seconds});
  final double seconds;
  @override
  Widget build(BuildContext context) => Frosted(
    dark: true,
    radius: 6,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      child: Text(
        timeLabel(seconds),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
  );
}

/// Keep relevance order, but collapse nearby frames of the same recording.
Map<String, List<FrameMatch>> groupMoments(List<FrameMatch> hits) {
  final groups = <String, List<FrameMatch>>{};
  for (final hit in hits) {
    final moments = groups.putIfAbsent(hit.sourceKey, () => []);
    final t = hit.seconds;
    if (moments.any(
      (m) => t != null && m.seconds != null && (t - m.seconds!).abs() < 6,
    )) {
      continue;
    }
    moments.add(hit);
  }
  return groups;
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.archive});
  final ArchiveController archive;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final query = TextEditingController();
  bool broad = false;
  final expandedVideos = <String>{};
  ArchiveController get archive => widget.archive;
  @override
  void initState() {
    super.initState();
    query.text = archive.activeQuery.isEmpty
        ? exampleQueries.first
        : archive.activeQuery;
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  /// Caption for hits from the bundled tour; other videos have no captions.
  String? tourLabel(FrameMatch match) =>
      archive.clipFor(match.hit)?.id == tourClipId
      ? tourStyleAt(match.seconds)
      : null;

  Future<void> search([String? text]) async {
    expandedVideos.clear();
    if (text != null) query.text = text;
    FocusManager.instance.primaryFocus?.unfocus();
    if (query.text.trim().isEmpty) return;
    if (!archive.connected || !archive.canRead) return;
    if (!archive.ready) {
      return;
    }
    await archive.search(query.text, maxDistance: broad ? 1.5 : .85);
  }

  void options() => showModalBottomSheet<void>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (ctx, update) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              title: const Text('Include looser matches'),
              subtitle: const Text(
                'Useful if the first search misses something.',
              ),
              value: broad,
              onChanged: (v) {
                setState(() => broad = v);
                update(() {});
                archive.invalidateSearch();
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Search details'),
              onTap: () {
                Navigator.pop(ctx);
                showSearchDetails(context, archive);
              },
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: archive,
    builder: (context, _) {
      final batch = archive.batch;
      final groups = groupMoments(batch?.matches ?? []);
      return Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          toolbarHeight: 80,
          titleSpacing: 8,
          title: SearchBar(
            key: const Key('search_box'),
            controller: query,
            hintText: 'Describe a house',
            leading: IconButton(
              tooltip: 'Back to videos',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.pop(context),
            ),
            onChanged: (_) => archive.invalidateSearch(),
            onSubmitted: (_) => search(),
            trailing: [
              IconButton(
                key: const Key('run_search'),
                tooltip: archive.searching ? 'Cancel search' : 'Search',
                icon: Icon(archive.searching ? Icons.close : Icons.search),
                onPressed: archive.searching
                    ? archive.invalidateSearch
                    : () => search(),
              ),
            ],
          ),
          actions: [
            IconButton(
              key: const Key('search_options'),
              tooltip: 'Search options',
              onPressed: options,
              icon: const Icon(Icons.more_vert),
            ),
          ],
        ),
        body: Column(
          children: [
            if (archive.searching || archive.connecting)
              const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  if (archive.busy) WorkStatus(archive: archive),
                  if (batch == null && !archive.searching) ...[
                    const SizedBox(height: 8),
                    Text('EXAMPLES', style: overline()),
                    const SizedBox(height: 8),
                    Text('Try a search', style: display(34, weight: 500)),
                    const SizedBox(height: 18),
                    ExampleQueries(onSelected: search),
                    const SizedBox(height: 24),
                    const Text(
                      'Or describe a house in your own words: the roof, the '
                      'walls, the porch, the setting.',
                      style: TextStyle(color: secondary, height: 1.45),
                    ),
                  ] else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: ExampleQueries(onSelected: search, compact: true),
                    ),
                  if (batch != null && groups.isEmpty) ...[
                    const SizedBox(height: 56),
                    Text(
                      'No matching moments',
                      textAlign: TextAlign.center,
                      style: display(30, weight: 500),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Try a different description.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: secondary),
                    ),
                    if (!broad)
                      Center(
                        child: TextButton(
                          onPressed: () {
                            setState(() => broad = true);
                            search();
                          },
                          child: const Text('Include looser matches'),
                        ),
                      ),
                  ],
                  if (groups.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Text(
                        '${groups.values.fold(0, (n, g) => n + g.length)} '
                        '${groups.values.fold(0, (n, g) => n + g.length) == 1 ? 'MATCH' : 'MATCHES'}'
                        ' · ${groups.length} ${groups.length == 1 ? 'VIDEO' : 'VIDEOS'}',
                        style: overline(),
                      ),
                    ),
                    for (final entry in groups.entries) ...[
                      Text(
                        archive.clipFor(entry.value.first.hit)?.title ??
                            (entry.value.first.fileName.isNotEmpty
                                ? entry.value.first.fileName
                                : entry.key),
                        style: display(30, weight: 600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        archive.clipFor(entry.value.first.hit) == null
                            ? 'Not stored on this device'
                            : city(archive.clipFor(entry.value.first.hit)!),
                        style: const TextStyle(color: secondary, fontSize: 13),
                      ),
                      const SizedBox(height: 12),
                      const SizedBox(height: 6),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final columns = constraints.maxWidth >= 600 ? 2 : 1;
                          final width =
                              (constraints.maxWidth - (columns - 1) * 16) /
                              columns;
                          final shown = expandedVideos.contains(entry.key)
                              ? entry.value.length
                              : entry.value.length.clamp(0, 2);
                          return Wrap(
                            spacing: 16,
                            runSpacing: 22,
                            children: [
                              for (var i = 0; i < shown; i++)
                                SizedBox(
                                  width: width,
                                  child: MomentTile(
                                    key: Key('moment_${entry.key}_$i'),
                                    hit: entry.value[i],
                                    label: tourLabel(entry.value[i]),
                                    large: true,
                                    onTap: () {
                                      final clip = archive.clipFor(
                                        entry.value[i].hit,
                                      );
                                      if (clip != null && !clip.remoteOnly) {
                                        showRecording(
                                          context,
                                          archive,
                                          clip,
                                          match: entry.value[i],
                                          moments: entry.value,
                                        );
                                      } else {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'This video is in the cloud but is not stored on this device.',
                                            ),
                                          ),
                                        );
                                      }
                                    },
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      if (entry.value.length > 2)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            key: Key('expand_${entry.key}'),
                            onPressed: () => setState(() {
                              if (!expandedVideos.add(entry.key)) {
                                expandedVideos.remove(entry.key);
                              }
                            }),
                            child: Text(
                              expandedVideos.contains(entry.key)
                                  ? 'Show fewer moments'
                                  : 'Show ${entry.value.length - 2} more moments',
                            ),
                          ),
                        ),
                      const SizedBox(height: 28),
                    ],
                  ],
                  if (archive.notice.isNotEmpty &&
                      archive.events.isNotEmpty &&
                      archive.events.first.error)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        archive.notice,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class ExampleQueries extends StatelessWidget {
  const ExampleQueries({
    super.key,
    required this.onSelected,
    this.compact = false,
  });
  final ValueChanged<String> onSelected;

  /// One scrollable row above results instead of a wrapped block.
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final chips = [
      for (final example in exampleQueries)
        ActionChip(
          key: Key('example_$example'),
          label: Text(example),
          onPressed: () => onSelected(example),
          backgroundColor: Colors.white,
          side: const BorderSide(color: hairline),
          shape: const StadiumBorder(),
          labelStyle: const TextStyle(color: ink, fontSize: 14),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        ),
    ];
    if (!compact) return Wrap(spacing: 8, runSpacing: 8, children: chips);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final chip in chips)
            Padding(padding: const EdgeInsets.only(right: 8), child: chip),
        ],
      ),
    );
  }
}

class MomentTile extends StatelessWidget {
  const MomentTile({
    super.key,
    required this.hit,
    required this.onTap,
    this.label,
    this.large = false,
  });
  final FrameMatch hit;
  final VoidCallback onTap;

  /// Optional caption, such as the tour style shown at this moment.
  final String? label;

  /// A full-width card with the caption under the frame, for search results.
  final bool large;

  Widget get _frame => hit.imageBytes != null
      ? Image.memory(
          hit.imageBytes!,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const MissingFrame(),
        )
      : const MissingFrame();

  @override
  Widget build(BuildContext context) => large ? _card() : _thumbnail();

  Widget _card() => Semantics(
    button: true,
    label:
        '${label == null ? '' : '$label, '}Play at ${hit.seconds == null ? 'unknown time' : timeLabel(hit.seconds!)}',
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _frame,
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: Frosted(
                      dark: true,
                      radius: 22,
                      child: const SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  label ?? 'Matching frame',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: display(26, weight: 600),
                ),
              ),
              if (hit.seconds != null)
                Text(
                  timeLabel(hit.seconds!),
                  style: const TextStyle(
                    color: secondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _thumbnail() => Semantics(
    button: true,
    label:
        '${label == null ? '' : '$label, '}Play at ${hit.seconds == null ? 'unknown time' : timeLabel(hit.seconds!)}',
    child: ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _frame,
          if (label != null)
            Positioned(
              left: 7,
              bottom: 7,
              right: hit.seconds == null ? 7 : 62,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Frosted(
                  dark: true,
                  radius: 6,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    child: Text(
                      label!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (hit.seconds != null)
            Positioned(
              bottom: 7,
              right: 7,
              child: TimeBadge(seconds: hit.seconds!),
            ),
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(onTap: onTap),
            ),
          ),
        ],
      ),
    ),
  );
}

Future<void> showRecording(
  BuildContext context,
  ArchiveController archive,
  ArchiveClip clip, {
  FrameMatch? match,
  List<FrameMatch> moments = const [],
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => RecordingSheet(
    archive: archive,
    clip: clip,
    match: match,
    moments: moments,
  ),
);

class RecordingSheet extends StatefulWidget {
  const RecordingSheet({
    super.key,
    required this.archive,
    required this.clip,
    this.match,
    this.moments = const [],
  });
  final ArchiveController archive;
  final ArchiveClip clip;
  final FrameMatch? match;
  final List<FrameMatch> moments;
  @override
  State<RecordingSheet> createState() => _RecordingSheetState();
}

class _RecordingSheetState extends State<RecordingSheet> {
  VideoPlayerController? player;
  String? error;
  String? _sessionId;
  bool _retired = false;
  bool get _current =>
      mounted && !_retired && widget.archive.sessionId == _sessionId;
  @override
  void initState() {
    super.initState();
    _sessionId = widget.archive.sessionId;
    widget.archive.addListener(_sessionChanged);
    unawaited(load());
  }

  void _sessionChanged() {
    if (_retired || widget.archive.sessionId == _sessionId) return;
    _retired = true;
    final old = player;
    player = null;
    old?.removeListener(refresh);
    unawaited(old?.dispose() ?? Future<void>.value());
    if (mounted) setState(() {});
  }

  Future<void> load() async {
    VideoPlayerController? next;
    try {
      final file = await widget.archive.localFile(widget.clip);
      if (!_current) return;
      next = VideoPlayerController.file(file);
      await next.initialize().timeout(const Duration(seconds: 20));
      if (!_current) {
        await next.dispose();
        return;
      }
      final seconds = widget.match?.seconds;
      if (seconds != null &&
          seconds <= next.value.duration.inMilliseconds / 1000) {
        await next.seekTo(Duration(milliseconds: (seconds * 1000).round()));
      }
      if (!_current) {
        await next.dispose();
        return;
      }
      next.addListener(refresh);
      setState(() => player = next);
    } on Object {
      await next?.dispose();
      if (_current) setState(() => error = 'This video could not be opened.');
    }
  }

  Future<void> removeLocalCopy() async {
    final uploaded = widget.clip.uploaded;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove device copy?'),
        content: Text(
          uploaded
              ? 'This removes only the copy on this device. The cloud copy remains searchable until you delete the complete cloud library.'
              : 'This removes the copy on this device and removes this local-only video from the library.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_remove_local_copy'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove device copy'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || !_current) return;
    final messenger = ScaffoldMessenger.of(context);
    final old = player;
    old?.removeListener(refresh);
    await old?.pause();
    await old?.dispose();
    player = null;
    if (!mounted || !_current) return;
    final result = await widget.archive.removeLocalCopy(widget.clip);
    if (!mounted || !_current) return;
    if (result == LocalRemovalResult.unavailable) {
      setState(
        () => error = 'The video could not be removed from this device.',
      );
      unawaited(load());
      return;
    }
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text(widget.archive.notice)));
  }

  void refresh() {
    if (_current) setState(() {});
  }

  @override
  void dispose() {
    widget.archive.removeListener(_sessionChanged);
    player?.removeListener(refresh);
    unawaited(player?.dispose() ?? Future.value());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_retired) return const SizedBox.shrink();
    final p = player;
    final length = p?.value.duration.inMilliseconds.toDouble() ?? 0;
    final position = (p?.value.position.inMilliseconds.toDouble() ?? 0).clamp(
      0.0,
      length,
    );
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.clip.title.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: overline(),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          widget.clip.id == tourClipId &&
                                  tourStyleAt(position / 1000) != null
                              ? 'Now showing: ${tourStyleAt(position / 1000)}'
                              : city(widget.clip),
                          key: const Key('now_showing'),
                          style: display(28, weight: 600),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close recording',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: AspectRatio(
                  aspectRatio: p?.value.aspectRatio ?? 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (p != null)
                        VideoPlayer(p)
                      else
                        ClipPoster(widget.clip),
                      if (p == null && error == null)
                        const Center(child: CircularProgressIndicator()),
                      if (p != null)
                        Positioned(
                          left: 8,
                          right: 8,
                          bottom: 8,
                          child: PlaybackControls(player: p),
                        ),
                    ],
                  ),
                ),
              ),
              if (error != null)
                Padding(padding: const EdgeInsets.all(16), child: Text(error!)),
              if (!widget.clip.bundled && widget.clip.path != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('remove_local_copy'),
                    onPressed:
                        widget.archive.busy ||
                            widget.archive.pendingJob.isNotEmpty
                        ? null
                        : removeLocalCopy,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Remove device copy'),
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (p != null) ...[
                if (widget.moments.length > 1) ...[
                  const SizedBox(height: 16),
                  Text('OTHER MOMENTS', style: overline()),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 86,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: widget.moments.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        final hit = widget.moments[i];
                        final active =
                            hit.seconds != null &&
                            (position / 1000 - hit.seconds!).abs() < 3;
                        return Container(
                          width: 118,
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: active ? accent : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          child: MomentTile(
                            hit: hit,
                            onTap: () {
                              if (hit.seconds != null) {
                                p.seekTo(
                                  Duration(
                                    milliseconds: (hit.seconds! * 1000).round(),
                                  ),
                                );
                              }
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class PlaybackControls extends StatelessWidget {
  const PlaybackControls({super.key, required this.player});
  final VideoPlayerController player;
  @override
  Widget build(BuildContext context) {
    final value = player.value;
    final length = value.duration.inMilliseconds.toDouble();
    final position = value.position.inMilliseconds.toDouble().clamp(
      0.0,
      length,
    );
    return Frosted(
      dark: true,
      radius: 12,
      child: Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Row(
          children: [
            IconButton(
              key: const Key('play_pause'),
              tooltip: value.isPlaying ? 'Pause' : 'Play',
              onPressed: () => value.isPlaying ? player.pause() : player.play(),
              icon: Icon(
                value.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                color: Colors.white,
              ),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2,
                  activeTrackColor: accentLight,
                  inactiveTrackColor: Colors.white30,
                  thumbColor: Colors.white,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 14,
                  ),
                ),
                child: Slider(
                  value: position,
                  max: length > 0 ? length : 1,
                  semanticFormatterCallback: (v) => timeLabel(v / 1000),
                  onChanged: (v) =>
                      player.seekTo(Duration(milliseconds: v.round())),
                ),
              ),
            ),
            Text(
              '${timeLabel(position / 1000)} / ${timeLabel(length / 1000)}',
              style: const TextStyle(
                fontSize: 11,
                color: Colors.white,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> prepareArchive(
  BuildContext context,
  ArchiveController archive,
) async {
  if (archive.busy || !archive.connected || !archive.canWrite) return;
  final sessionId = archive.sessionId;
  if (archive.pendingJob.isNotEmpty) {
    unawaited(archive.resumeIndex());
    return;
  }
  final count = archive.clips.where((c) => !c.uploaded).length;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Prepare videos for search?'),
      content: Text(
        count == 0
            ? 'Rebuild the visual index for these videos?'
            : '$count ${count == 1 ? 'video' : 'videos'} will be uploaded to the search service. This can take a minute.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Prepare'),
        ),
      ],
    ),
  );
  if (confirmed == true && context.mounted && archive.sessionId == sessionId) {
    unawaited(archive.uploadAndIndex());
  }
}

class WorkStatus extends StatelessWidget {
  const WorkStatus({super.key, required this.archive});
  final ArchiveController archive;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      children: [
        LinearProgressIndicator(value: archive.progress, minHeight: 3),
        Row(
          children: [
            Expanded(
              child: Text(archive.phase, style: const TextStyle(fontSize: 13)),
            ),
            TextButton(
              onPressed: archive.stopWork,
              child: Text(
                archive.pendingJob.isEmpty ? 'Cancel' : 'Stop waiting',
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class StorageDeletionPage extends StatelessWidget {
  const StorageDeletionPage({super.key, required this.archive});
  final ArchiveController archive;

  Future<void> deleteCloudLibrary(BuildContext context) async {
    final sessionId = archive.sessionId;
    final previewApproved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete cloud library?'),
        content: const Text(
          'This affects all cloud videos, metadata, and search indexes in this issued library scope. Videos stored on this device remain.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Preview deletion'),
          ),
        ],
      ),
    );
    if (previewApproved != true ||
        !context.mounted ||
        archive.sessionId != sessionId) {
      return;
    }
    final preview = await archive.previewCloudLibraryDeletion();
    if (!context.mounted || archive.sessionId != sessionId) return;
    if (preview == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(archive.notice)));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Deletion preview'),
        content: Text(
          'Cloud data selected: ${preview.removedBytes} bytes\n'
          'Metadata rows selected: ${preview.sqlRowsDeleted}\n'
          'Preview time: ${preview.executionTimeMs.toStringAsFixed(0)} ms\n\n'
          'Deleting removes the complete cloud library and search indexes. Device videos remain.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_delete_cloud_library'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete cloud library'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !context.mounted ||
        archive.sessionId != sessionId) {
      return;
    }
    await archive.deleteCloudLibrary();
    if (!context.mounted || archive.sessionId != sessionId) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(archive.notice)));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: archive,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Storage & deletion')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Your videos have three separate retention domains:',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.phone_android),
            title: Text('Device MP4 and manifest'),
            subtitle: Text(
              'Kept until explicit local removal, app uninstall or platform cleanup, or operating-system storage eviction where applicable.',
            ),
          ),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.cloud_outlined),
            title: Text('Cloud video and metadata'),
            subtitle: Text(
              'Removing a device copy does not remove its uploaded cloud copy.',
            ),
          ),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.manage_search),
            title: Text('Derived search index'),
            subtitle: Text(
              'Complete cloud deletion also removes the searchable index.',
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Signing out keeps videos on this device and in the cloud.',
          ),
          const SizedBox(height: 20),
          if (archive.pendingJob.isNotEmpty)
            const Text(
              'Cloud processing is still running. Wait for it to finish before deletion.',
            ),
          if (archive.busy) WorkStatus(archive: archive),
          FilledButton.icon(
            key: const Key('delete_cloud_library'),
            onPressed: archive.canDeleteCloudLibrary
                ? () => deleteCloudLibrary(context)
                : null,
            icon: const Icon(Icons.delete_forever_outlined),
            label: const Text('Delete cloud library'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Stopping the wait cannot undo a deletion already committed by the server.',
            style: TextStyle(color: secondary, fontSize: 12),
          ),
        ],
      ),
    ),
  );
}

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key, required this.archive});
  final ArchiveController archive;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: archive,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Sync history')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (archive.busy)
            Padding(
              padding: const EdgeInsets.all(16),
              child: WorkStatus(archive: archive),
            ),
          if (archive.events.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No uploads or searches yet.'),
            ),
          for (final event in archive.events)
            ListTile(
              leading: Icon(
                event.error ? Icons.error_outline : Icons.check,
                size: 20,
              ),
              title: Text(event.title),
              subtitle: Text(event.detail),
            ),
        ],
      ),
    ),
  );
}

Future<void> showSearchDetails(
  BuildContext context,
  ArchiveController archive,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) {
    final batch = archive.batch;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Search details', style: TextStyle(fontSize: 22)),
            const SizedBox(height: 16),
            if (batch == null)
              const Text('Run a search first.')
            else ...[
              Text(
                'Server results: ${batch.total}\nWithin distance filter: ${batch.matches.length}\n'
                'Search request: ${batch.roundTripMs} ms\nServer execution: ${batch.serverMs.toStringAsFixed(0)} ms\n'
                'Frame retrieval: ${batch.imageMs} ms',
              ),
              const SizedBox(height: 16),
              const Text(
                'Nearby frames from the same video are combined in the results. Distance is lower-is-better; it is not similarity or confidence.',
              ),
            ],
          ],
        ),
      ),
    );
  },
);
