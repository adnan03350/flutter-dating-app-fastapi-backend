import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

typedef Json = Map<String, dynamic>;

final storiesProvider = FutureProvider.autoDispose<List<Json>>((ref) async => ((await ref.read(apiProvider).get('/stories')) as List).cast<Json>());
final momentsProvider = FutureProvider.autoDispose<List<Json>>((ref) async => ((await ref.read(apiProvider).get('/moments')) as List).cast<Json>());

/// Picks a photo/video, uploads it, and returns (key, kind) or null.
Future<(String, String)?> pickAndUpload(WidgetRef ref, BuildContext context, String purpose) async {
  final picker = ImagePicker();
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.photo_outlined), title: const Text('Photo'), onTap: () => Navigator.pop(ctx, 'photo')),
        ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Camera'), onTap: () => Navigator.pop(ctx, 'camera')),
        ListTile(leading: const Icon(Icons.videocam_outlined), title: const Text('Video (30s max)'), onTap: () => Navigator.pop(ctx, 'video')),
      ]),
    ),
  );
  if (choice == null) return null;
  final XFile? f = switch (choice) {
    'photo' => await picker.pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85),
    'camera' => await picker.pickImage(source: ImageSource.camera, maxWidth: 1600, imageQuality: 85),
    _ => await picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(seconds: 30)),
  };
  if (f == null) return null;
  try {
    final r = await ref.read(apiProvider).upload('/media/upload', await f.readAsBytes(), f.name, fields: {'purpose': purpose});
    return (r['key'] as String, r['kind'] as String);
  } on ApiException catch (e) {
    if (context.mounted) toast(context, e.message);
    return null;
  }
}

class MomentsScreen extends ConsumerWidget {
  const MomentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final moments = ref.watch(momentsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Moments')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: VeoColors.pink,
        foregroundColor: Colors.white,
        onPressed: () => _newMoment(context, ref),
        icon: const Icon(Icons.add_a_photo_outlined),
        label: const Text('Share'),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(momentsProvider);
          ref.invalidate(storiesProvider);
        },
        child: ListView(children: [
          const _StoriesRow(),
          moments.when(
            loading: () => const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator())),
            error: (e, _) => Padding(padding: const EdgeInsets.all(24), child: Text('$e')),
            data: (items) => items.isEmpty
                ? const SizedBox(height: 360, child: StateView(icon: Icons.auto_stories_outlined, title: 'No moments yet', message: 'Share a photo or short video to start. You\'ll see posts from people you can see here.'))
                : Column(children: [for (final m in items) _MomentCard(m: m)]),
          ),
          const SizedBox(height: 90),
        ]),
      ),
    );
  }

  Future<void> _newMoment(BuildContext context, WidgetRef ref) async {
    final up = await pickAndUpload(ref, context, 'moment');
    if (up == null || !context.mounted) return;
    final c = TextEditingController();
    final caption = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(24, 0, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: c, maxLength: 500, maxLines: 3, autofocus: true, decoration: const InputDecoration(hintText: 'Add a caption')),
          GradientButton(label: 'Post moment', onPressed: () => Navigator.pop(ctx, c.text.trim())),
        ]),
      ),
    );
    if (caption == null) return;
    try {
      await ref.read(apiProvider).post('/moments', {'media_key': up.$1, 'kind': up.$2, 'caption': caption});
      ref.invalidate(momentsProvider);
    } on ApiException catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }
}

class _StoriesRow extends ConsumerWidget {
  const _StoriesRow();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stories = ref.watch(storiesProvider).value ?? const <Json>[];
    return SizedBox(
      height: 104,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), children: [
        _StoryBubble(
          label: 'Your story',
          child: const Icon(Icons.add, color: Colors.white),
          onTap: () async {
            final up = await pickAndUpload(ref, context, 'story');
            if (up == null) return;
            try {
              await ref.read(apiProvider).post('/stories', {'media_key': up.$1, 'kind': up.$2, 'visibility': 'followers'});
              ref.invalidate(storiesProvider);
              if (context.mounted) toast(context, 'Story posted for 24 hours (visible to followers)');
            } on ApiException catch (e) {
              if (context.mounted) toast(context, e.message);
            }
          },
        ),
        for (final g in stories)
          _StoryBubble(
            label: g['display_name'] as String,
            ring: true,
            child: VeoAvatar(g['display_name'] as String, size: 54),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => StoryViewer(group: g))),
          ),
      ]),
    );
  }
}

class _StoryBubble extends StatelessWidget {
  final String label;
  final Widget child;
  final VoidCallback onTap;
  final bool ring;
  const _StoryBubble({required this.label, required this.child, required this.onTap, this.ring = false});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: GestureDetector(
          onTap: onTap,
          child: Column(children: [
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: ring ? VeoColors.brand : null, color: ring ? null : VeoColors.surfaceHi),
              child: Container(width: 58, height: 58, decoration: const BoxDecoration(shape: BoxShape.circle, color: VeoColors.bg), alignment: Alignment.center, child: child),
            ),
            const SizedBox(height: 4),
            SizedBox(width: 68, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: VeoColors.muted))),
          ]),
        ),
      );
}

class StoryViewer extends ConsumerStatefulWidget {
  final Json group;
  const StoryViewer({super.key, required this.group});
  @override
  ConsumerState<StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends ConsumerState<StoryViewer> {
  int _i = 0;

  @override
  Widget build(BuildContext context) {
    final stories = (widget.group['stories'] as List).cast<Json>();
    final s = stories[_i];
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTapUp: (d) {
          final left = d.localPosition.dx < MediaQuery.of(context).size.width / 3;
          setState(() => _i = left ? (_i - 1).clamp(0, stories.length - 1) : _i + 1);
          if (_i >= stories.length) Navigator.pop(context);
        },
        child: SafeArea(
          child: Stack(children: [
            Positioned.fill(child: _MediaView(url: mediaUrl(s['url'] as String?), kind: s['kind'] as String)),
            Positioned(top: 8, left: 12, right: 12, child: Row(children: [for (var k = 0; k < stories.length; k++) Expanded(child: Container(height: 3, margin: const EdgeInsets.symmetric(horizontal: 2), decoration: BoxDecoration(color: k <= _i ? Colors.white : Colors.white24, borderRadius: BorderRadius.circular(2))))])),
            Positioned(top: 20, left: 12, child: Row(children: [VeoAvatar(widget.group['display_name'] as String, size: 32), const SizedBox(width: 8), Text(widget.group['display_name'] as String, style: const TextStyle(fontWeight: FontWeight.w700))])),
            Positioned(top: 12, right: 4, child: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context))),
            if ((s['caption'] as String).isNotEmpty) Positioned(left: 20, right: 20, bottom: 96, child: Text(s['caption'] as String, style: const TextStyle(fontSize: 18, shadows: [Shadow(blurRadius: 8)]))),
            Positioned(left: 0, right: 0, bottom: 24, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (final e in ['❤️', '🔥', '😍', '👏'])
                IconButton(
                  iconSize: 30,
                  onPressed: () async {
                    try {
                      await ref.read(apiProvider).post('/stories/${s['id']}/react', {'emoji': e});
                      if (context.mounted) toast(context, 'Sent $e');
                    } on ApiException catch (err) {
                      if (context.mounted) toast(context, err.message);
                    }
                  },
                  icon: Text(e),
                ),
            ])),
          ]),
        ),
      ),
    );
  }
}

class _MediaView extends StatefulWidget {
  final String url;
  final String kind;
  const _MediaView({required this.url, required this.kind});
  @override
  State<_MediaView> createState() => _MediaViewState();
}

class _MediaViewState extends State<_MediaView> {
  VideoPlayerController? _vc;

  @override
  void initState() {
    super.initState();
    if (widget.kind == 'video') {
      _vc = VideoPlayerController.networkUrl(Uri.parse(widget.url))
        ..initialize().then((_) {
          if (mounted) {
            setState(() {});
            _vc!.setLooping(true);
            _vc!.play();
          }
        });
    }
  }

  @override
  void dispose() {
    _vc?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_vc != null) {
      return _vc!.value.isInitialized ? AspectRatio(aspectRatio: _vc!.value.aspectRatio, child: VideoPlayer(_vc!)) : const Center(child: CircularProgressIndicator());
    }
    return Image.network(widget.url, fit: BoxFit.contain, errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image_outlined, size: 48)));
  }
}

class _MomentCard extends ConsumerStatefulWidget {
  final Json m;
  const _MomentCard({required this.m});
  @override
  ConsumerState<_MomentCard> createState() => _MomentCardState();
}

class _MomentCardState extends ConsumerState<_MomentCard> {
  late bool _liked = widget.m['liked_by_me'] == true;
  late int _likes = widget.m['likes'] as int;

  Future<void> _like() async {
    setState(() {
      _liked = !_liked;
      _likes += _liked ? 1 : -1;
    });
    try {
      await ref.read(apiProvider).post('/moments/${widget.m['id']}/like');
    } on ApiException catch (e) {
      setState(() {
        _liked = !_liked;
        _likes += _liked ? 1 : -1;
      });
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ListTile(
          leading: VeoAvatar(m['display_name'] as String, size: 40),
          title: Text(m['display_name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
          trailing: IconButton(
            icon: const Icon(Icons.flag_outlined),
            tooltip: 'Report',
            onPressed: () async {
              try {
                await ref.read(apiProvider).post('/report/${m['user_id']}', {'reason': 'inappropriate', 'context': 'moment:${m['id']}'});
                if (context.mounted) toast(context, 'Reported — thank you');
              } on ApiException catch (e) {
                if (context.mounted) toast(context, e.message);
              }
            },
          ),
        ),
        AspectRatio(aspectRatio: 1, child: m['kind'] == 'video' ? _MediaView(url: mediaUrl(m['url'] as String?), kind: 'video') : Image.network(mediaUrl(m['url'] as String?), fit: BoxFit.cover, width: double.infinity, errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image_outlined, size: 48)))),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
          child: Row(children: [
            IconButton(onPressed: _like, icon: Icon(_liked ? Icons.favorite : Icons.favorite_border, color: _liked ? VeoColors.pink : null)),
            Text('$_likes'),
            IconButton(onPressed: () => _comments(context), icon: const Icon(Icons.mode_comment_outlined)),
            Text('${m['comments']}'),
          ]),
        ),
        if ((m['caption'] as String).isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: Text(m['caption'] as String)),
      ]),
    );
  }

  void _comments(BuildContext context) {
    showModalBottomSheet(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _CommentsSheet(momentId: widget.m['id'] as int));
  }
}

class _CommentsSheet extends ConsumerStatefulWidget {
  final int momentId;
  const _CommentsSheet({required this.momentId});
  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  final _c = TextEditingController();
  List<Json>? _items;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = ((await ref.read(apiProvider).get('/moments/${widget.momentId}/comments')) as List).cast<Json>();
    if (mounted) setState(() => _items = r);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(context).viewInsets.bottom + 16),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.55,
          child: Column(children: [
            Expanded(
              child: _items == null
                  ? const Center(child: CircularProgressIndicator())
                  : _items!.isEmpty
                      ? const StateView(icon: Icons.chat_bubble_outline, title: 'Be the first to comment')
                      : ListView(children: [for (final c in _items!) ListTile(leading: VeoAvatar(c['display_name'] as String, size: 36), title: Text(c['display_name'] as String, style: const TextStyle(fontSize: 13, color: VeoColors.muted)), subtitle: Text(c['body'] as String, style: const TextStyle(fontSize: 15, color: Colors.white)))]),
            ),
            Row(children: [
              Expanded(child: TextField(controller: _c, maxLength: 500, decoration: const InputDecoration(hintText: 'Add a comment', counterText: ''))),
              IconButton.filled(
                onPressed: () async {
                  final t = _c.text.trim();
                  if (t.isEmpty) return;
                  _c.clear();
                  try {
                    await ref.read(apiProvider).post('/moments/${widget.momentId}/comments', {'body': t});
                    await _load();
                    ref.invalidate(momentsProvider);
                  } on ApiException catch (e) {
                    if (context.mounted) toast(context, e.message);
                  }
                },
                icon: const Icon(Icons.send_rounded),
              ),
            ]),
          ]),
        ),
      );
}
