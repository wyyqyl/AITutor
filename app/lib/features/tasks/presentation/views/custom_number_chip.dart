import 'package:ai_tutor/core/ui/design.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class CustomNumberChip extends StatelessWidget {
  const CustomNumberChip({
    super.key,
    required this.selected,
    required this.enabled,
    required this.label,
    required this.controller,
    required this.focus,
    required this.onSelect,
    required this.onChanged,
    this.inputKey,
  });

  final bool selected, enabled;
  final String label;
  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback onSelect;
  final ValueChanged<String> onChanged;
  final Key? inputKey;

  @override
  Widget build(BuildContext context) => ChoiceChip(
    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
    showCheckmark: false,
    selected: selected,
    onSelected: enabled ? (_) => onSelect() : null,
    label: selected
        ? SizedBox(
            width: MediaQuery.textScalerOf(context).scale(26),
            child: Semantics(
              label: label,
              child: TextField(
                key: inputKey,
                controller: controller,
                focusNode: focus,
                enabled: enabled,
                style: context.type.labelLarge,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(2),
                ],
                decoration: const InputDecoration.collapsed(hintText: '–'),
                onChanged: onChanged,
              ),
            ),
          )
        : Text(context.copy.exerciseCustom),
  );
}
