import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common.dart';
import '../../models/platform_model.dart';
import 'yosei_theme.dart';

/// Fires a macOS key combination over RustDesk's session FFI.
Future<void> sendMacShortcut(
  SessionID sessionId,
  String keyName, {
  bool ctrl = false,
  bool alt = false,
  bool shift = false,
  bool command = false,
}) async {
  await bind.sessionInputKey(
    sessionId: sessionId,
    name: keyName,
    down: false,
    press: true,
    alt: alt,
    ctrl: ctrl,
    shift: shift,
    command: command,
  );
}

/// Non-intrusive multi-finger gesture layer that adds Yosei-style macOS
/// gestures on top of RustDesk's 1- and 2-finger touch/trackpad handlers:
///   - 3-finger swipe left/right : Switch macOS Spaces (Ctrl + Right / Left)
///   - 3-finger swipe up         : Mission Control (Ctrl + Up)
///   - 3-finger swipe down       : App Expose (Ctrl + Down)
///   - 4-finger swipe left/right : Switch macOS Apps (Cmd + Tab / Cmd + Shift + Tab)
///   - 4-finger tap              : Toggle floating session controls
class YoseiMultiTouchLayer extends StatefulWidget {
  final Widget child;
  final SessionID sessionId;
  final VoidCallback onToggleControls;

  const YoseiMultiTouchLayer({
    super.key,
    required this.child,
    required this.sessionId,
    required this.onToggleControls,
  });

  @override
  State<YoseiMultiTouchLayer> createState() => _YoseiMultiTouchLayerState();
}

class _YoseiMultiTouchLayerState extends State<YoseiMultiTouchLayer> {
  final Map<int, Offset> _downPos = {};
  final Map<int, Offset> _currPos = {};
  int _peakPointers = 0;
  DateTime? _gestureStart;
  bool _triggered = false;

  String? _hudLabel;
  IconData? _hudIcon;
  Timer? _hudTimer;

  @override
  void dispose() {
    _hudTimer?.cancel();
    super.dispose();
  }

  void _showHud(String label, IconData icon) {
    _hudTimer?.cancel();
    setState(() {
      _hudLabel = label;
      _hudIcon = icon;
    });
    _hudTimer = Timer(const Duration(milliseconds: 950), () {
      if (mounted) {
        setState(() {
          _hudLabel = null;
          _hudIcon = null;
        });
      }
    });
  }

  Offset _averageDelta() {
    if (_downPos.isEmpty) return Offset.zero;
    double dx = 0;
    double dy = 0;
    int count = 0;
    for (final entry in _downPos.entries) {
      final cur = _currPos[entry.key];
      if (cur != null) {
        dx += (cur.dx - entry.value.dx);
        dy += (cur.dy - entry.value.dy);
        count++;
      }
    }
    if (count == 0) return Offset.zero;
    return Offset(dx / count, dy / count);
  }

  void _onPointerDown(PointerDownEvent e) {
    if (_downPos.isEmpty) {
      _peakPointers = 0;
      _triggered = false;
      _gestureStart = DateTime.now();
    }
    _downPos[e.pointer] = e.position;
    _currPos[e.pointer] = e.position;
    if (_downPos.length > _peakPointers) {
      _peakPointers = _downPos.length;
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (!_downPos.containsKey(e.pointer)) return;
    _currPos[e.pointer] = e.position;

    if (_triggered || _downPos.length < 3) return;
    final avg = _averageDelta();
    const threshold = 58.0;

    if (_downPos.length == 3) {
      if (avg.dx.abs() > threshold && avg.dx.abs() > avg.dy.abs() * 1.35) {
        _triggered = true;
        HapticFeedback.mediumImpact();
        if (avg.dx < 0) {
          sendMacShortcut(widget.sessionId, 'VK_RIGHT', ctrl: true);
          _showHud('Next Space', Icons.arrow_forward_rounded);
        } else {
          sendMacShortcut(widget.sessionId, 'VK_LEFT', ctrl: true);
          _showHud('Previous Space', Icons.arrow_back_rounded);
        }
      }
    } else if (_downPos.length >= 4) {
      if (avg.dx.abs() > threshold && avg.dx.abs() > avg.dy.abs() * 1.35) {
        _triggered = true;
        HapticFeedback.mediumImpact();
        if (avg.dx < 0) {
          sendMacShortcut(widget.sessionId, 'VK_TAB', command: true);
          _showHud('Next App', Icons.swap_horiz_rounded);
        } else {
          sendMacShortcut(widget.sessionId, 'VK_TAB', command: true, shift: true);
          _showHud('Previous App', Icons.swap_horiz_rounded);
        }
      } else if (avg.dy.abs() > threshold && avg.dy.abs() > avg.dx.abs() * 1.35) {
        _triggered = true;
        HapticFeedback.mediumImpact();
        if (avg.dy < 0) {
          sendMacShortcut(widget.sessionId, 'VK_UP', ctrl: true);
          _showHud('Mission Control', Icons.grid_view_rounded);
        } else {
          sendMacShortcut(widget.sessionId, 'VK_DOWN', ctrl: true);
          _showHud('App Exposé', Icons.layers_rounded);
        }
      }
    }
  }

  void _onPointerUpOrCancel(int pointer) {
    final avgBeforeClear = _averageDelta();
    _downPos.remove(pointer);
    _currPos.remove(pointer);

    if (_downPos.isEmpty) {
      final elapsed = _gestureStart == null
          ? const Duration(seconds: 10)
          : DateTime.now().difference(_gestureStart!);
      if (!_triggered &&
          _peakPointers >= 4 &&
          elapsed.inMilliseconds < 380 &&
          avgBeforeClear.distance < 32) {
        HapticFeedback.selectionClick();
        widget.onToggleControls();
      }
      _peakPointers = 0;
      _triggered = false;
      _gestureStart = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: (e) => _onPointerUpOrCancel(e.pointer),
          onPointerCancel: (e) => _onPointerUpOrCancel(e.pointer),
          child: widget.child,
        ),
        if (_hudLabel != null)
          Positioned(
            top: MediaQuery.of(context).padding.top + 64,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: AnimatedOpacity(
                  opacity: _hudLabel != null ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 160),
                  child: YoseiGlass(
                    borderRadius: 999,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _hudIcon ?? Icons.touch_app_rounded,
                          size: 16,
                          color: YoseiColors.bronze,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _hudLabel!,
                          style: const TextStyle(
                            color: YoseiColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
