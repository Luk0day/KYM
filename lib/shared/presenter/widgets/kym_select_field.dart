import 'package:flutter/material.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';

/// Opção de um [KymSelectField].
class KymSelectOption<T> {
  const KymSelectOption(this.value, this.label);

  final T value;
  final String label;
}

/// Lista de escolha com o rótulo do [KymTextField] em cima.
class KymSelectField<T> extends StatelessWidget {
  const KymSelectField({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
    this.hintText,
    this.enabled = true,
  });

  final String label;
  final List<KymSelectOption<T>> options;
  final T? value;
  final ValueChanged<T?> onChanged;
  final String? hintText;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(child: Text(label, style: AppTextStyles.fieldLabel)),
        const SizedBox(height: 6),
        Semantics(
          label: label,
          child: DropdownButtonFormField<T>(
            initialValue: value,
            isExpanded: true,
            onChanged: enabled ? onChanged : null,
            icon: const Icon(
              Icons.expand_more_rounded,
              color: AppColors.textSecondary,
            ),
            style: AppTextStyles.body,
            dropdownColor: AppColors.surface,
            hint: hintText == null
                ? null
                : Text(
                    hintText!,
                    style: AppTextStyles.body.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
            items: [
              for (final option in options)
                DropdownMenuItem<T>(
                  value: option.value,
                  child: Text(
                    option.label,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
