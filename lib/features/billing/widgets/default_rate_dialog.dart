import 'package:material_ui/material_ui.dart';
import 'package:m18_residences_admin/utils/dirty_form.dart';
import 'package:m18_residences_shared/m18_residences_shared.dart';

/// Edits the electricity rate new bills start from; returns the new rate. Bills already made keep their own.
/// Test ids: `default-rate`, `default-rate-save`.
class DefaultRateDialog extends StatefulWidget {
  final int rate;

  const DefaultRateDialog({super.key, required this.rate});

  @override
  State<DefaultRateDialog> createState() => _DefaultRateDialogState();
}

class _DefaultRateDialogState extends State<DefaultRateDialog> with DirtyTracking {
  final _formKey = GlobalKey<FormState>();
  late final _rateController = TextEditingController(text: '${widget.rate}');

  @override
  void initState() {
    super.initState();
    markPristine();
  }

  @override
  void dispose() {
    _rateController.dispose();
    super.dispose();
  }

  @override
  List<Object?> get formSnapshot => [int.tryParse(_rateController.text.trim())];

  bool _canSave() => isDirty;

  void _submit() {
    if (!_canSave()) return;
    if (_formKey.currentState?.validate() != true) return;
    Navigator.of(context).pop(int.parse(_rateController.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AppModal(
      leading: AppModal.icon(context, Icons.bolt_outlined),
      title: 'Default Electricity Rate',
      subtitle: 'New bills start from it; bills already made keep their own rate',
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FormSaveButton(
          id: 'default-rate-save',
          label: 'Save',
          canSave: _canSave,
          onPressed: _submit,
          disabledReason: 'Nothing changed yet',
          listenable: _rateController,
        ),
      ],
      child: Form(
        key: _formKey,
        child: AppModalSection(
          label: 'Rate',
          child: CustomTextFormField(
            controller: _rateController,
            labelText: 'Pesos per kWh',
            semanticsId: 'default-rate',
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            prefixIcon: const Icon(Icons.bolt_outlined),
            validator: validateElectricityRate,
            onFieldSubmitted: (_) => _submit(),
          ),
        ),
      ),
    );
  }
}

/// A rate field's value: a whole number from 0 to [BillingSettings.maxElectricityRate].
String? validateElectricityRate(String? value) {
  final rate = int.tryParse(value?.trim() ?? '');
  if (rate == null || rate < 0 || rate > BillingSettings.maxElectricityRate) {
    return 'A whole number from 0 to ${BillingSettings.maxElectricityRate}';
  }
  return null;
}
