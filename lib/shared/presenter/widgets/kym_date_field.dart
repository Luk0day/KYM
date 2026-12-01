import 'package:flutter/material.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';
import '../../../app/theme/app_theme.dart';

/// Campo de data: mostra a data escolhida e abre o seletor do sistema ao
/// toque. Com valor, oferece limpar.
class KymDateField extends StatelessWidget {
  const KymDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.firstDate,
    required this.lastDate,
    this.hintText = 'Escolher data',
    this.errorText,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final DateTime firstDate;
  final DateTime lastDate;
  final String hintText;
  final String? errorText;

  static String format(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  Future<void> _pick(BuildContext context) async {
    // O seletor exige a data inicial dentro do intervalo. Uma data já gravada
    // antes de [firstDate] (ex.: equipamento instalado em 1985) alarga o
    // início para continuar selecionável; uma depois de [lastDate] abre no
    // limite, que segue valendo.
    final initial = value ?? lastDate;
    final first = initial.isBefore(firstDate) ? initial : firstDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(lastDate) ? lastDate : initial,
      firstDate: first,
      lastDate: lastDate,
      helpText: label,
      cancelText: 'Cancelar',
      confirmText: 'Escolher',
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final date = value;
    final hasError = errorText != null;
    final borderColor = hasError ? AppColors.accent : AppColors.border;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(child: Text(label, style: AppTextStyles.fieldLabel)),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: label,
                value: date == null ? 'Não informada' : format(date),
                hint: 'Toque para escolher a data',
                excludeSemantics: true,
                child: Material(
                  color: AppColors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                    side: BorderSide(color: borderColor),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                    onTap: () => _pick(context),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: AppTheme.fieldHeight,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.calendar_today_outlined,
                              size: 20,
                              color: AppColors.textSecondary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                date == null ? hintText : format(date),
                                style: AppTextStyles.body.copyWith(
                                  color: date == null
                                      ? AppColors.textSecondary
                                      : AppColors.textPrimary,
                                ),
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
            if (date != null) ...[
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Limpar $label',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.close_rounded),
                color: AppColors.textSecondary,
                onPressed: () => onChanged(null),
              ),
            ],
          ],
        ),
        if (hasError) ...[
          const SizedBox(height: 6),
          Text(
            errorText!,
            style: AppTextStyles.metadata.copyWith(color: AppColors.accent),
          ),
        ],
      ],
    );
  }
}
