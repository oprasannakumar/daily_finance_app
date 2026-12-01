import 'package:flutter/material.dart';
import 'top_island_toast.dart';

/// A rounded swipe-to-delete wrapper matching the partial-reveal + full-swipe
/// delete interaction. Clips the crimson `DELETE` background to [borderRadius].
class SwipeToDeleteWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback onDelete;
  final Future<bool> Function()? confirmDelete;
  final VoidCallback? onUndo;
  final String? deleteToastMessage;
  final VoidCallback? onSwipeRight;
  final String rightLabel;
  final IconData rightIcon;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry margin;
  final bool enabled;
  final bool allowPartialReveal;
  final BoxBorder? border;
  final BoxBorder? backgroundBorder;

  const SwipeToDeleteWrapper({
    super.key,
    required this.child,
    required this.onDelete,
    this.confirmDelete,
    this.onUndo,
    this.deleteToastMessage,
    this.onSwipeRight,
    this.rightLabel = 'LOAD',
    this.rightIcon = Icons.edit_note_rounded,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.margin = EdgeInsets.zero,
    this.enabled = true,
    this.allowPartialReveal = true,
    this.border,
    this.backgroundBorder,
  });

  @override
  State<SwipeToDeleteWrapper> createState() => _SwipeToDeleteWrapperState();
}

class _SwipeToDeleteWrapperState extends State<SwipeToDeleteWrapper>
    with SingleTickerProviderStateMixin {
  static const double _revealWidth = 116.0;

  late final AnimationController _controller;
  double _dragOffset = 0.0;
  double _animStart = 0.0;
  double _animEnd = 0.0;
  bool _isDeleting = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    )..addListener(() {
        setState(() {
          _dragOffset = _animStart +
              (_animEnd - _animStart) *
                  Curves.easeOutCubic.transform(_controller.value);
        });
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    _animStart = _dragOffset;
    _animEnd = target;
    _controller.forward(from: 0.0);
  }

  Future<void> _triggerDelete() async {
    if (_isDeleting) return;
    bool ok = true;
    if (widget.confirmDelete != null) {
      ok = await widget.confirmDelete!();
    } else {
      ok = await showDialog<bool>(
            context: context,
            builder: (dlgCtx) => AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: const Text('Confirm Delete'),
              content: const Text('Are you sure you want to delete this item?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dlgCtx).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
                  onPressed: () => Navigator.of(dlgCtx).pop(true),
                  child: const Text('Delete'),
                ),
              ],
            ),
          ) ??
          false;
    }
    if (!mounted) return;
    if (!ok) {
      _animateTo(0.0);
      return;
    }
    _isDeleting = true;
    widget.onDelete();
    if (widget.onUndo != null) {
      TopIslandToast.show(
        context,
        message: widget.deleteToastMessage ?? 'Item deleted',
        backgroundColor: const Color(0xFFEF4444),
        icon: Icons.delete_outline_rounded,
        duration: const Duration(seconds: 10),
        actionLabel: 'Undo',
        onAction: widget.onUndo,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return Padding(
        padding: widget.margin,
        child: widget.child,
      );
    }

    return Padding(
      padding: widget.margin,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width;

          return ClipRRect(
            borderRadius: widget.borderRadius,
            child: Stack(
              children: [
                if (_dragOffset > 0.5 && widget.onSwipeRight != null)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: 0,
                    width: _dragOffset.clamp(0.0, maxWidth),
                    child: Padding(
                      padding: EdgeInsets.only(right: _dragOffset > 8 ? 6 : 0),
                      child: GestureDetector(
                        onTap: _dragOffset > 20 ? () {
                          _animateTo(0.0);
                          widget.onSwipeRight?.call();
                        } : null,
                        child: ClipRRect(
                          borderRadius: widget.borderRadius,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: widget.borderRadius,
                              border: widget.backgroundBorder,
                              gradient: const LinearGradient(
                                colors: [Color(0xFF0D9488), Color(0xFF14B8A6)],
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                              ),
                            ),
                            alignment: Alignment.centerLeft,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              physics: const NeverScrollableScrollPhysics(),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      widget.rightIcon,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      widget.rightLabel,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                        letterSpacing: 0.7,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_dragOffset < -0.5)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 0,
                    width: (-_dragOffset).clamp(0.0, maxWidth),
                    child: Padding(
                      padding: EdgeInsets.only(left: _dragOffset < -8 ? 6 : 0),
                      child: GestureDetector(
                        onTap: _dragOffset < -20 ? _triggerDelete : null,
                        child: ClipRRect(
                          borderRadius: widget.borderRadius,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: widget.borderRadius,
                              border: widget.backgroundBorder,
                              gradient: const LinearGradient(
                                colors: [Color(0xFFDC2626), Color(0xFFEF4444)],
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                              ),
                            ),
                            alignment: Alignment.centerRight,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              reverse: true,
                              physics: const NeverScrollableScrollPhysics(),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 16),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'DELETE',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                        letterSpacing: 0.7,
                                      ),
                                    ),
                                    SizedBox(width: 6),
                                    Icon(
                                      Icons.delete_outline_rounded,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Transform.translate(
                  offset: Offset(_dragOffset, 0),
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _dragOffset.abs() > 10 ? () => _animateTo(0.0) : null,
                    onHorizontalDragStart: (_) => _controller.stop(),
                    onHorizontalDragUpdate: (details) {
                      final minDrag = -maxWidth;
                      final maxDrag = widget.onSwipeRight != null ? maxWidth : 0.0;
                      setState(() {
                        _dragOffset =
                            (_dragOffset + details.delta.dx).clamp(minDrag, maxDrag);
                      });
                    },
                    onHorizontalDragEnd: (details) {
                      final vx = details.primaryVelocity ?? 0.0;
                      if (_dragOffset <= -maxWidth * (widget.allowPartialReveal ? 0.35 : 0.25) ||
                          vx < (widget.allowPartialReveal ? -550 : -350)) {
                        _animateTo(-maxWidth);
                        _triggerDelete();
                      } else if (widget.allowPartialReveal &&
                          (_dragOffset <= -36 || (vx < -200 && _dragOffset < 0))) {
                        _animateTo(-_revealWidth);
                      } else if (widget.onSwipeRight != null &&
                          (_dragOffset >= 80 || vx > 300)) {
                        _animateTo(0.0);
                        widget.onSwipeRight!();
                      } else if (widget.onSwipeRight != null &&
                          (_dragOffset >= 36 || (vx > 200 && _dragOffset > 0))) {
                        _animateTo(_revealWidth);
                      } else {
                        _animateTo(0.0);
                      }
                    },
                    onHorizontalDragCancel: () => _animateTo(0.0),
                    child: widget.child,
                  ),
                ),
                if (widget.border != null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: widget.borderRadius,
                          border: widget.border,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
