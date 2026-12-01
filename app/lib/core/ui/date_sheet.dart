import 'package:material_ui/material_ui.dart';

import 'design.dart';

Future<DateTime?> showDateSheet({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
}) {
  final input = GlobalKey<FormState>();
  var selected = initialDate;
  var typing = false;
  return showSelectableSheet<DateTime>(
    context: context,
    maxWidth: 440,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final copy = MaterialLocalizations.of(context);
        return SheetPanel(
          title: Row(
            children: [
              Expanded(child: Text(copy.datePickerHelpText)),
              IconButton(
                tooltip: typing
                    ? copy.calendarModeButtonLabel
                    : copy.inputDateModeButtonLabel,
                icon: Icon(typing ? Icons.calendar_month : Icons.edit_outlined),
                onPressed: () {
                  if (typing && input.currentState?.validate() == true) {
                    input.currentState?.save();
                  }
                  setState(() => typing = !typing);
                },
              ),
            ],
          ),
          content: typing
              ? Form(
                  key: input,
                  child: InputDatePickerFormField(
                    initialDate: selected,
                    firstDate: firstDate,
                    lastDate: lastDate,
                    onDateSaved: (date) => selected = date,
                    onDateSubmitted: (date) => Navigator.pop(context, date),
                  ),
                )
              : CalendarDatePicker(
                  initialDate: selected,
                  firstDate: firstDate,
                  lastDate: lastDate,
                  onDateChanged: (date) => selected = date,
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(copy.cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () {
                if (typing) {
                  if (input.currentState?.validate() != true) return;
                  input.currentState?.save();
                }
                Navigator.pop(context, selected);
              },
              child: Text(copy.okButtonLabel),
            ),
          ],
        );
      },
    ),
  );
}
