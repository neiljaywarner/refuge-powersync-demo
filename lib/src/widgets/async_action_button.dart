// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Visual treatment for [AsyncActionButton].
enum AsyncActionButtonVariant {
  /// Primary filled action.
  filled,

  /// Secondary outlined action.
  outlined,

  /// Low-emphasis text action.
  text,
}

/// Button that runs one async action at a time.
///
/// While [onPressed] is in flight the label is replaced with an inline spinner
/// and further taps are ignored. Errors restore the idle button. A completion
/// after dispose is ignored.
class AsyncActionButton extends StatefulWidget {
  /// Creates a button with a [label] and/or a custom [child].
  const AsyncActionButton({
    super.key,
    required this.onPressed,
    this.label,
    this.child,
    this.variant = .filled,
    this.style,
    this.busyLabel,
    this.semanticLabel,
  }) : assert(
         label != null || child != null,
         'Provide a label, a child, or both.',
       );

  /// Async work started by a tap. Null disables the button.
  final Future<void> Function()? onPressed;

  /// Visible text used when [child] is omitted.
  final String? label;

  /// Custom idle content. Takes precedence over [label].
  final Widget? child;

  /// Filled, outlined, or text treatment.
  final AsyncActionButtonVariant variant;

  /// Optional style forwarded to the underlying Material button.
  final ButtonStyle? style;

  /// Semantics label announced while the action is running.
  final String? busyLabel;

  /// Semantics label announced while idle. Defaults to [label].
  final String? semanticLabel;

  @override
  State<AsyncActionButton> createState() => _AsyncActionButtonState();
}

class _AsyncActionButtonState extends State<AsyncActionButton> {
  var _busy = false;

  bool get _enabled => widget.onPressed != null && !_busy;

  Future<void> _handlePressed() async {
    final action = widget.onPressed;
    if (action == null || _busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      // Keep the control usable after a failed action.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final idleLabel = widget.semanticLabel ?? widget.label;
    final semanticsLabel = _busy ? (widget.busyLabel ?? idleLabel) : idleLabel;
    final onPressed = _enabled ? _handlePressed : null;
    final child = !_busy
        ? _idleChild
        : semanticsLabel != null
        ? const _BusySpinner()
        : Stack(
            alignment: .center,
            children: [
              Opacity(
                opacity: 0,
                alwaysIncludeSemantics: true,
                child: IgnorePointer(child: _idleChild),
              ),
              const ExcludeSemantics(child: _BusySpinner()),
            ],
          );

    final button = switch (widget.variant) {
      .filled => FilledButton(
        onPressed: onPressed,
        style: widget.style,
        child: child,
      ),
      .outlined => OutlinedButton(
        onPressed: onPressed,
        style: widget.style,
        child: child,
      ),
      .text => TextButton(
        onPressed: onPressed,
        style: widget.style,
        child: child,
      ),
    };

    // Child-only buttons keep the child's accessible name unless we replace it.
    return Semantics(
      button: true,
      enabled: _enabled,
      label: semanticsLabel,
      liveRegion: _busy,
      excludeSemantics: semanticsLabel != null,
      onTap: semanticsLabel != null && _enabled ? _handlePressed : null,
      child: button,
    );
  }

  Widget get _idleChild => widget.child ?? Text(widget.label!);
}

class _BusySpinner extends StatelessWidget {
  const _BusySpinner();

  @override
  Widget build(BuildContext context) => const SizedBox(
    key: Key('async_action_button_spinner'),
    width: 18,
    height: 18,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}
