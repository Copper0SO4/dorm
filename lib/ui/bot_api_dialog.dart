import 'package:material_ui/material_ui.dart';

import '../domain/preferences.dart';
import '../game/bot_api.dart';
import '../game/bot_profile.dart';
import 'common.dart';

Future<void> showBotApiDialog(
  BuildContext context,
  DormController controller, {
  BotApiSettings api = const BotApiSettings(),
}) => showDialog<void>(
  context: context,
  builder: (_) => _BotApiDialog(controller: controller, api: api),
);

class _BotApiDialog extends StatefulWidget {
  const _BotApiDialog({required this.controller, required this.api});

  final DormController controller;
  final BotApiSettings api;

  @override
  State<_BotApiDialog> createState() => _BotApiDialogState();
}

class _PresetDraft {
  _PresetDraft({
    required this.id,
    required this.name,
    required this.provider,
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    required this.effort,
    this.modelInfo,
  });

  final String id;
  String name;
  BotProvider provider;
  String baseUrl;
  String model;
  String apiKey;
  BotEffort effort;
  BotModel? modelInfo;

  BotConfigPreset toPreset() => BotConfigPreset(
    id: id,
    name: name.trim().isEmpty ? provider.label : name.trim(),
    provider: provider,
    baseUrl: baseUrl.trim(),
    model: model.trim(),
    apiKey: apiKey.trim(),
    effort: effort,
    modelInfo: modelInfo,
  );
}

class _BotApiDialogState extends State<_BotApiDialog> {
  late final DormPreferences _prefs = widget.controller.repository.preferences;
  late final List<_PresetDraft> _presets;
  late String _activeId;
  late var _enabled = _prefs.botApiEnabled;

  late final TextEditingController _name;
  late final TextEditingController _base;
  late final TextEditingController _model;
  late final TextEditingController _key;
  late BotProvider _provider;
  late BotEffort _effort;
  late List<BotModel> _models;

  var _loaded = false;
  var _obscure = true;
  String? _working;
  String? _error;
  String? _success;

  @override
  void initState() {
    super.initState();
    final (loadedPresets, activeId) = BotProfile.loadPresets(_prefs);
    _presets = [
      for (final p in loadedPresets)
        _PresetDraft(
          id: p.id,
          name: p.name,
          provider: p.provider,
          baseUrl: p.baseUrl,
          model: p.model,
          apiKey: p.apiKey,
          effort: p.effort,
          modelInfo: p.modelInfo,
        ),
    ];
    _activeId = activeId;
    final current = _currentPreset;
    _provider = current.provider;
    _effort = current.effort;
    _name = TextEditingController(text: current.name);
    _base = TextEditingController(text: current.baseUrl);
    _model = TextEditingController(text: current.model);
    _key = TextEditingController(text: current.apiKey);
    _models = [?current.modelInfo];
  }

  _PresetDraft get _currentPreset =>
      _presets.firstWhere((p) => p.id == _activeId, orElse: () => _presets.first);

  void _syncCurrentPreset() {
    final slot = _currentPreset;
    slot.name = _name.text.trim().isEmpty ? _provider.label : _name.text.trim();
    slot.provider = _provider;
    slot.baseUrl = _base.text.trim();
    slot.model = _model.text.trim();
    slot.apiKey = _key.text.trim();
    slot.effort = _effort;
    slot.modelInfo = _models
        .where((entry) => entry.id == slot.model)
        .firstOrNull;
  }

  void _loadPresetToEditors(_PresetDraft target) {
    _activeId = target.id;
    _provider = target.provider;
    _effort = target.effort;
    _name.text = target.name;
    _base.text = target.baseUrl;
    _model.text = target.model;
    _key.text = target.apiKey;
    _models = [?target.modelInfo];
    _loaded = false;
    _clearMessage();
  }

  void _selectPreset(String id) {
    if (id == _activeId) return;
    _syncCurrentPreset();
    final target = _presets.firstWhere((p) => p.id == id);
    setState(() => _loadPresetToEditors(target));
  }

  void _addPreset() {
    _syncCurrentPreset();
    final provider = _provider;
    var index = _presets.length + 1;
    var candidateName = '${provider.label} $index';
    while (_presets.any((p) => p.name == candidateName)) {
      index++;
      candidateName = '${provider.label} $index';
    }
    final next = _PresetDraft(
      id: 'preset_${DateTime.now().microsecondsSinceEpoch}',
      name: candidateName,
      provider: provider,
      baseUrl: provider.defaultBase,
      model: provider.defaultModel,
      apiKey: '',
      effort: provider.defaultEffort,
    );
    setState(() {
      _presets.add(next);
      _loadPresetToEditors(next);
    });
  }

  void _deleteCurrentPreset() {
    if (_presets.length <= 1) return;
    final idx = _presets.indexWhere((p) => p.id == _activeId);
    if (idx < 0) return;
    setState(() {
      _presets.removeAt(idx);
      final next = _presets[idx.clamp(0, _presets.length - 1)];
      _loadPresetToEditors(next);
    });
  }

  BotProfile _draft({required String key, required bool enabled}) => BotProfile(
    enabled: enabled,
    provider: _provider,
    baseUrl: _base.text.trim(),
    model: _model.text.trim(),
    effort: _effort,
    apiKey: key,
    modelInfo: _models
        .where((entry) => entry.id == _model.text.trim())
        .firstOrNull,
    presetName: _name.text.trim(),
  );

  String get _effectiveKey => _key.text.trim();

  @override
  void dispose() {
    _name.dispose();
    _base.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  void _clearMessage() {
    _error = null;
    _success = null;
  }

  void _credentialsChanged() {
    setState(() {
      _models = [];
      _loaded = false;
      _clearMessage();
    });
  }

  void _switchProvider(BotProvider next) {
    if (next == _provider) return;
    final prev = _provider;
    setState(() {
      _provider = next;
      if (_base.text.trim().isEmpty || _base.text.trim() == prev.defaultBase) {
        _base.text = next.defaultBase;
      }
      if (_model.text.trim().isEmpty ||
          _model.text.trim() == prev.defaultModel) {
        _model.text = next.defaultModel;
      }
      if (_name.text.trim().isEmpty || _name.text.trim() == prev.label) {
        _name.text = next.label;
      }
      _effort = next.defaultEffort;
      _models = [];
      _loaded = false;
      _clearMessage();
    });
  }

  Future<void> _check(
    String label,
    Future<void> Function(BotProfile) work,
  ) async {
    final profile = _draft(key: _effectiveKey, enabled: false);
    setState(() {
      _clearMessage();
      _working = label;
    });
    try {
      await work(profile);
    } on BotHttpException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) {
        setState(() => _error = errorText(error, fallback: '无法连接电脑 API。'));
      }
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  Future<void> _loadModels() async {
    await _check('正在获取模型…', (profile) async {
      final models = await widget.api.listModels(profile);
      if (!mounted) return;
      setState(() {
        _models = models;
        _loaded = true;
        _success = models.isEmpty ? '接口没有返回可用模型' : '已获取 ${models.length} 个模型';
      });
    });
    if (mounted && _error == null && _models.isNotEmpty) await _pickModel();
  }

  Future<void> _pickModel() async {
    final model = await showDialog<BotModel>(
      context: context,
      builder: (_) =>
          _ModelPicker(models: _models, selected: _model.text.trim()),
    );
    if (model == null || !mounted) return;
    setState(() {
      _model.text = model.id;
      final profile = _draft(key: '', enabled: false);
      if (!profile.effortOptions.contains(_effort)) {
        _effort = profile.effortOptions.contains(BotEffort.low)
            ? BotEffort.low
            : (model.defaultEffort ?? BotEffort.automatic);
      }
      _clearMessage();
    });
  }

  Future<void> _testConnection() => _check('正在测试连接…', (profile) async {
    final duration = await widget.api.testConnection(profile);
    if (mounted) {
      setState(() => _success = '测试通过 · ${duration.inMilliseconds} 毫秒');
    }
  });

  void _save() {
    _syncCurrentPreset();
    final key = _effectiveKey;
    final profile = _draft(key: key, enabled: _enabled && key.isNotEmpty);
    final problem = profile.validate();
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final encoded = BotProfile.encodePresets(
      [for (final p in _presets) p.toPreset()],
      _activeId,
    );
    try {
      widget.controller.updatePreferences(
        (current) => current.copyWith(
          botApiEnabled: profile.enabled,
          botProvider: profile.provider.name,
          botApiBase: profile.baseUrl,
          botApiModel: profile.model,
          botEffort: profile.effectiveEffort.name,
          botApiKey: profile.apiKey,
          botModelMetadata: profile.modelInfo?.encode() ?? '',
          botProviderConfigs: encoded,
        ),
      );
      Navigator.pop(context);
    } catch (error) {
      setState(() => _error = errorText(error, fallback: '保存 AI 设置失败'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _working != null;
    final profile = _draft(key: '', enabled: false);
    final metadata = profile.modelInfo;
    final theme = Theme.of(context);
    final effortHelp = metadata?.efforts != null
        ? '等级来自模型接口。'
        : profile.effortOptions.length == 1
        ? '当前模型使用服务端默认配置。'
        : _loaded
        ? '模型列表未公布等级，可测试当前配置。'
        : '可获取模型及其公布的思考等级。';
    return AlertDialog(
      scrollable: true,
      title: const Text('AI 模型设置'),
      content: SizedBox(
        width: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('启用 AI 接口'),
              subtitle: const Text('仅保存在本机，不参与云同步'),
              value: _enabled,
              onChanged: busy
                  ? null
                  : (value) => setState(() => _enabled = value),
            ),
            Text('已保存配置', style: theme.textTheme.labelLarge),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final preset in _presets)
                  ChoiceChip(
                    label: Text(
                      preset.id == _activeId
                          ? (_key.text.trim().isNotEmpty
                                ? '${_name.text.trim().isEmpty ? _provider.label : _name.text.trim()} ✓'
                                : (_name.text.trim().isEmpty
                                      ? _provider.label
                                      : _name.text.trim()))
                          : (preset.apiKey.isNotEmpty
                                ? '${preset.name} ✓'
                                : preset.name),
                    ),
                    selected: preset.id == _activeId,
                    onSelected: busy ? null : (_) => _selectPreset(preset.id),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add, size: 16),
                  label: const Text('新建配置'),
                  onPressed: busy ? null : _addPreset,
                ),
              ],
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: TextField(
                    controller: _name,
                    enabled: !busy,
                    onChanged: (_) => setState(_clearMessage),
                    decoration: const InputDecoration(
                      labelText: '配置名称',
                      isDense: true,
                    ),
                  ),
                ),
                if (_presets.length > 1)
                  IconButton(
                    tooltip: '删除当前配置',
                    onPressed: busy ? null : _deleteCurrentPreset,
                    icon: Icon(
                      Icons.delete_outline,
                      color: theme.colorScheme.error,
                    ),
                  ),
              ],
            ),
            Text('接口协议', style: theme.textTheme.labelLarge),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final provider in BotProvider.values)
                  ChoiceChip(
                    label: Text(provider.label),
                    selected: _provider == provider,
                    onSelected: busy ? null : (_) => _switchProvider(provider),
                  ),
              ],
            ),
            TextField(
              controller: _base,
              enabled: !busy,
              keyboardType: TextInputType.url,
              autocorrect: false,
              onChanged: (_) => _credentialsChanged(),
              decoration: const InputDecoration(labelText: 'API 地址'),
            ),
            TextField(
              controller: _key,
              enabled: !busy,
              obscureText: _obscure,
              enableSuggestions: false,
              autocorrect: false,
              onChanged: (_) => _credentialsChanged(),
              decoration: InputDecoration(
                labelText: 'API 密钥',
                hintText: '输入 ${_provider.label} 密钥',
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_key.text.isNotEmpty)
                      IconButton(
                        tooltip: '清空当前密钥',
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                _key.clear();
                                _clearMessage();
                              }),
                        icon: const Icon(Icons.clear, size: 18),
                      ),
                    IconButton(
                      tooltip: _obscure ? '显示密钥' : '隐藏密钥',
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            TextField(
              controller: _model,
              enabled: !busy,
              autocorrect: false,
              onChanged: (_) => setState(_clearMessage),
              decoration: const InputDecoration(labelText: '模型'),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton(
                  onPressed: busy ? null : _loadModels,
                  child: Text(_loaded ? '刷新模型' : '获取模型'),
                ),
                if (_loaded && _models.isNotEmpty)
                  TextButton(
                    onPressed: busy ? null : _pickModel,
                    child: Text('选择模型（${_models.length}）'),
                  ),
                OutlinedButton(
                  onPressed: busy ? null : _testConnection,
                  child: const Text('测试连接'),
                ),
              ],
            ),
            const Text('思考等级'),
            Wrap(
              spacing: 8,
              runSpacing: 5,
              children: [
                for (final effort in profile.effortOptions)
                  ChoiceChip(
                    label: Text(
                      effort == BotEffort.automatic &&
                              metadata?.defaultEffort != null
                          ? '服务端默认（${metadata!.defaultEffort!.label}）'
                          : effort.label,
                    ),
                    selected: profile.effectiveEffort == effort,
                    onSelected: busy
                        ? null
                        : (_) => setState(() {
                            _effort = effort;
                            _clearMessage();
                          }),
                  ),
              ],
            ),
            Text(effortHelp, style: theme.textTheme.bodySmall),
            if (_working case final message?)
              Row(
                spacing: 8,
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  Text(message),
                ],
              ),
            if ((_error ?? _success) case final message?)
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: TextStyle(
                    color: _error == null
                        ? theme.colorScheme.primary
                        : theme.colorScheme.error,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: busy ? null : _save, child: const Text('保存')),
      ],
    );
  }
}

class _ModelPicker extends StatefulWidget {
  const _ModelPicker({required this.models, required this.selected});

  final List<BotModel> models;
  final String selected;

  @override
  State<_ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<_ModelPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.models
        .where((model) => model.label.toLowerCase().contains(_query))
        .toList();
    return AlertDialog(
      title: const Text('从 API 选择模型'),
      content: SizedBox(
        width: 420,
        height: (MediaQuery.sizeOf(context).height * .43).clamp(100.0, 340.0),
        child: Column(
          spacing: 8,
          children: [
            TextField(
              decoration: const InputDecoration(
                labelText: '搜索模型',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(child: Text('没有匹配的模型'))
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final model = filtered[index];
                        return ListTile(
                          title: Text(
                            model.name.isEmpty ? model.id : model.name,
                          ),
                          subtitle: model.name == model.id || model.name.isEmpty
                              ? null
                              : Text(model.id),
                          selected: model.id == widget.selected,
                          onTap: () => Navigator.pop(context, model),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ],
    );
  }
}
