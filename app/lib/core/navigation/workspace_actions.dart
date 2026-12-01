import 'package:material_ui/material_ui.dart';

class WorkspaceActionScope extends InheritedWidget {
  const WorkspaceActionScope({
    super.key,
    required this.actions,
    this.floatingAction,
    required super.child,
  });

  final ValueNotifier<List<Widget>> actions;
  final ValueNotifier<Widget?>? floatingAction;

  @override
  bool updateShouldNotify(WorkspaceActionScope oldWidget) =>
      actions != oldWidget.actions ||
      floatingAction != oldWidget.floatingAction;
}

class WorkspaceActions extends StatefulWidget {
  const WorkspaceActions({
    super.key,
    this.actions = const [],
    this.floatingAction,
    required this.child,
  });

  final List<Widget> actions;
  final Widget? floatingAction;
  final Widget child;

  @override
  State<WorkspaceActions> createState() => _WorkspaceActionsState();
}

class _WorkspaceActionsState extends State<WorkspaceActions> {
  ValueNotifier<List<Widget>>? _toolbar;
  ValueNotifier<Widget?>? _floating;
  List<Widget>? _registered;
  Widget? _registeredFloating;

  void _clear() {
    final toolbar = _toolbar;
    final registered = _registered;
    if (toolbar != null && registered != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (identical(toolbar.value, registered)) toolbar.value = const [];
      });
    }
    final floating = _floating;
    final registeredFloating = _registeredFloating;
    if (floating != null && registeredFloating != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (identical(floating.value, registeredFloating)) {
          floating.value = null;
        }
      });
    }
    _registered = null;
    _registeredFloating = null;
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<WorkspaceActionScope>();
    final toolbar = scope?.actions;
    final floating = scope?.floatingAction;
    if (_toolbar != toolbar || _floating != floating) {
      _clear();
      _toolbar = toolbar;
      _floating = floating;
    }
    if (toolbar != null && (ModalRoute.isCurrentOf(context) ?? true)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _toolbar != toolbar ||
            _floating != floating ||
            ModalRoute.of(context)?.isCurrent == false) {
          return;
        }
        toolbar.value = _registered = widget.actions;
        if (floating != null) {
          floating.value = _registeredFloating = widget.floatingAction;
        }
      });
    } else {
      _clear();
    }
    return widget.child;
  }
}
