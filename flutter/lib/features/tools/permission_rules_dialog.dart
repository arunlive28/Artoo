import 'package:flutter/material.dart';

import '../../core/artoo_backend.dart';
import '../../src/rust/api.dart';
import '../../themes/app_themes.dart';

class PermissionRulesDialog extends StatefulWidget {
  final ArtooBackend backend;
  final List<ApiPermissionRule> initialRules;
  final bool initialJsonFallback;

  const PermissionRulesDialog({
    super.key,
    required this.backend,
    required this.initialRules,
    required this.initialJsonFallback,
  });

  @override
  State<PermissionRulesDialog> createState() => _PermissionRulesDialogState();
}

class _PermissionRulesDialogState extends State<PermissionRulesDialog> {
  late List<ApiPermissionRule> _rules;
  late bool _jsonFallback;
  final _toolCtrl = TextEditingController(text: 'run_command');
  final _patternCtrl = TextEditingController(text: 'cargo test*');
  ApiPermissionDecision _decision = ApiPermissionDecision.allow;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _rules = List.of(widget.initialRules);
    _jsonFallback = widget.initialJsonFallback;
  }

  @override
  void dispose() {
    _toolCtrl.dispose();
    _patternCtrl.dispose();
    super.dispose();
  }

  void _addRule() {
    final tool = _toolCtrl.text.trim();
    final pattern = _patternCtrl.text.trim();
    if (tool.isEmpty) return;
    setState(() {
      _rules.add(
        ApiPermissionRule(
          tool: tool,
          pattern: pattern.isEmpty ? '*' : pattern,
          decision: _decision,
        ),
      );
      _patternCtrl.clear();
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await widget.backend.savePermissionRules(_rules);
    await widget.backend.setJsonToolFallback(_jsonFallback);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sem = context.semanticColors;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: StyledSurface(
        width: 560,
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Tool Permissions & Fallback Parser',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: p.onSurface,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
              Text(
                'Destructive shell commands always remain denied regardless of rules.',
                style: TextStyle(
                  fontSize: 11,
                  color: p.onSurface.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'JSON-block tool-call fallback',
                  style: TextStyle(fontSize: 12.5, color: p.onSurface),
                ),
                subtitle: Text(
                  'Parse ```tool_call``` / ```json``` blocks for small local models.',
                  style: TextStyle(
                    fontSize: 11,
                    color: p.onSurface.withValues(alpha: 0.58),
                  ),
                ),
                value: _jsonFallback,
                onChanged: (v) => setState(() => _jsonFallback = v),
              ),
              const Divider(height: 16),
              for (var i = 0; i < _rules.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_rules[i].tool}  •  ${_rules[i].pattern}',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11.5,
                            color: p.onSurface,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: (_rules[i].decision ==
                                      ApiPermissionDecision.allow
                                  ? sem.success
                                  : _rules[i].decision ==
                                          ApiPermissionDecision.deny
                                      ? sem.danger
                                      : sem.warning)
                              .withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _rules[i].decision.name.toUpperCase(),
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: _rules[i].decision ==
                                    ApiPermissionDecision.allow
                                ? sem.success
                                : _rules[i].decision ==
                                        ApiPermissionDecision.deny
                                    ? sem.danger
                                    : sem.warning,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() => _rules.removeAt(i)),
                        icon: Icon(
                          Icons.delete_outline,
                          size: 16,
                          color: p.onSurface.withValues(alpha: 0.5),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    width: 130,
                    child: TextField(
                      controller: _toolCtrl,
                      decoration: const InputDecoration(labelText: 'Tool'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _patternCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Glob pattern',
                        hintText: 'src/** or cargo test*',
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  DropdownButton<ApiPermissionDecision>(
                    value: _decision,
                    items: const [
                      DropdownMenuItem(
                        value: ApiPermissionDecision.allow,
                        child: Text('Allow', style: TextStyle(fontSize: 12)),
                      ),
                      DropdownMenuItem(
                        value: ApiPermissionDecision.ask,
                        child: Text('Ask', style: TextStyle(fontSize: 12)),
                      ),
                      DropdownMenuItem(
                        value: ApiPermissionDecision.deny,
                        child: Text('Deny', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _decision = v);
                    },
                  ),
                  IconButton(
                    tooltip: 'Add rule',
                    onPressed: _addRule,
                    icon: const Icon(Icons.add_circle_outline, size: 19),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  StyledButton(
                    label: _saving ? 'Saving…' : 'Save',
                    icon: Icons.check,
                    onPressed: _saving ? null : _save,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
