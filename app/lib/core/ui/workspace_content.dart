import 'package:material_ui/material_ui.dart';

import 'design.dart';

class SelectableContent extends StatelessWidget {
  const SelectableContent({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // An offstage route can build before its scroll view has been laid out.
    builder: (_, _) => SelectionArea(child: child),
  );
}

class IdentityPage extends StatelessWidget {
  const IdentityPage({
    super.key,
    this.title,
    required this.children,
    this.action,
  });

  final String? title;
  final Widget? action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= compactWidth;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(wide ? 32 : 20, 24, wide ? 32 : 20, 40),
      child: SelectableContent(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 18,
              children: [
                if (title != null || action != null)
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 16,
                    runSpacing: 12,
                    children: [
                      if (title != null)
                        Semantics(
                          header: true,
                          child: Text(
                            title!,
                            style: context.type.headlineMedium,
                          ),
                        ),
                      ?action,
                    ],
                  ),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
