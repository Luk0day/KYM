import 'package:flutter/material.dart';

import '../../../../app/theme/app_text_styles.dart';

class TabPlaceholderPage extends StatelessWidget {
  const TabPlaceholderPage({
    super.key,
    required this.title,
    this.subtitle,
    this.action,
    this.children = const [],
  });

  final String title;
  final String? subtitle;

  /// No topo, à direita do título (por exemplo, o indicador de sync).
  final Widget? action;

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            LayoutBuilder(
              builder: (context, constraints) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(title, style: AppTextStyles.screenTitle),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 4),
                          Text(subtitle!, style: AppTextStyles.metadata),
                        ],
                      ],
                    ),
                  ),
                  if (action case final action?) ...[
                    const SizedBox(width: 12),
                    // Largura própria, colada à direita; com fonte grande,
                    // no máximo metade da linha (o rótulo quebra).
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth / 2,
                      ),
                      child: action,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 32),
            if (children.isEmpty)
              const Text(
                'Em construção',
                textAlign: TextAlign.center,
                style: AppTextStyles.metadata,
              )
            else
              ...children,
          ],
        ),
      ),
    );
  }
}
