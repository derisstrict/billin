import 'package:billin/common/c_app_bar.dart';
import 'package:billin/common/c_colors.dart';
import 'package:billin/common/c_container.dart';
import 'package:billin/service/base_url_config.dart';
import 'package:billin/service/group_service.dart';
import 'package:billin/service/receipt_service.dart';
import 'package:billin/service/remote_ai_config.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DeveloperSetting extends StatelessWidget {
  const DeveloperSetting({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CColors.background,
      appBar: const CAppBar('Developer Setting'),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              _ServerUrlSection(
                title: 'Llama.cpp Server',
                fieldLabel: 'Llama Base URL',
                hintText: 'http://127.0.0.1:9931',
                config: ReceiptService.baseUrlConfig,
                presets: const [
                  (label: 'Localhost', url: 'http://127.0.0.1:9931'),
                  (label: 'Android Emulator', url: 'http://10.0.2.2:9931'),
                ],
              ),
              const SizedBox(height: 16),
              _ServerUrlSection(
                title: 'BillIn API Server',
                fieldLabel: 'BillIn API Base URL',
                hintText: 'http://10.0.2.2:5000',
                config: GroupService.baseUrlConfig,
                presets: const [
                  (label: 'Localhost', url: 'http://127.0.0.1:5000'),
                  (label: 'Android Emulator', url: 'http://10.0.2.2:5000'),
                ],
              ),
              const SizedBox(height: 16),
              _RemoteAiSection(config: ReceiptService.remoteAiConfig),
              SizedBox(height: 16,),
              _OtherSettingsSection()
            ],
          ),
        ),
      ),
    );
  }
}

class _OtherSettingsSection extends StatefulWidget {
  @override
  State<_OtherSettingsSection> createState() => _OtherSettingsSectionState();
}

class _OtherSettingsSectionState extends State<_OtherSettingsSection> {
  bool isSwitched = false;

  @override
  initState() {
    super.initState();
    getPrefs();
  }

  Future getPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final getPrefs = prefs.getBool('skipScan');
     if (getPrefs != null) {
      isSwitched = getPrefs;
     }
  }

  Future setPrefs(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('skipScan', value);
  }

  @override
  Widget build(BuildContext context) {
    // TODO: implement build
    return CContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text("Other settings",
                style: TextStyle(
                  fontWeight: FontWeight(600),
                  fontSize: 16
                ),
              )
            ],
          ),
          Row(
            children: [
              Text("Bypass scanner"),
              Spacer(),
              FutureBuilder(
                future: getPrefs(), 
                builder: (context, snapshot) {
                  return Switch(
                    activeThumbColor: CColors.accent,
                    value: isSwitched, 
                    onChanged: (bool value) {
                      setState(() {
                        isSwitched = value;
                        setPrefs(value);
                      });
                    }
                  );
                })
            ],
          )
          
        ],
      ) 
      
    );
  }
}

class _ServerUrlSection extends StatefulWidget {
  const _ServerUrlSection({
    required this.title,
    required this.fieldLabel,
    required this.hintText,
    required this.config,
    required this.presets,
  });

  final String title;
  final String fieldLabel;
  final String hintText;
  final BaseUrlConfig config;
  final List<({String label, String url})> presets;

  @override
  State<_ServerUrlSection> createState() => _ServerUrlSectionState();
}

class _ServerUrlSectionState extends State<_ServerUrlSection> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlController;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.config.currentUrl);
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving || !(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() => _isSaving = true);
    try {
      await widget.config.setUrl(_urlController.text);
      _urlController.text = widget.config.currentUrl;
      if (!mounted) {
        return;
      }
      _showMessage(
        '${widget.fieldLabel} diperbarui: ${widget.config.currentUrl}',
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _reset() async {
    if (_isSaving) {
      return;
    }

    setState(() => _isSaving = true);
    try {
      await widget.config.resetUrl();
      _urlController.text = widget.config.currentUrl;
      _formKey.currentState?.validate();
      if (!mounted) {
        return;
      }
      _showMessage('${widget.fieldLabel} direset ke default.');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _applyPreset(String url) {
    _urlController.text = url;
    _formKey.currentState?.validate();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return CContainer(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              spacing: 5,
              children: [
                // Icon(
                //   Symbols.bring_your_own_ip,
                //   weight: 600,
                //   color: CColors.accent,
                // ),
                Text(
                  widget.title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: CColors.text,
                  ),
                ),
                const Spacer(),
                ValueListenableBuilder<String>(
                  valueListenable: widget.config.notifier,
                  builder: (context, activeUrl, _) {
                    return Text(
                      activeUrl,
                      style: TextStyle(
                        fontSize: 12,
                        color: CColors.textGray,
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 24),
            TextFormField(
              controller: _urlController,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (value) => setState(() {}),
              decoration: InputDecoration(
                labelText: widget.fieldLabel,
                labelStyle: TextStyle(color: CColors.accent),
                hintText: widget.hintText,
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: CColors.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: CColors.accent, width: 2),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              validator: (value) => BaseUrlConfig.validate(value ?? ''),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in widget.presets)
                  ActionChip(
                    label: Text(preset.label,
                      style: TextStyle(
                        color: _urlController.text == preset.url ? Colors.white : Colors.black
                      ),
                    ),
                    backgroundColor: _urlController.text == preset.url ? CColors.accent : Colors.white,
                    side: BorderSide(color: CColors.border),
                    onPressed:
                        _isSaving ? null : () => setState(() {
                          _applyPreset(preset.url);
                        }),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _isSaving ? null : _reset,
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: CColors.border),
                    ),
                    child: const Text(
                      'Reset',
                      style: TextStyle(color: Colors.black),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: CColors.accent,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _isSaving ? null : _save,
                    child: const Text('Simpan'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RemoteAiSection extends StatefulWidget {
  const _RemoteAiSection({required this.config});

  final RemoteAiConfig config;

  @override
  State<_RemoteAiSection> createState() => _RemoteAiSectionState();
}

class _RemoteAiSectionState extends State<_RemoteAiSection> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlController;
  late final TextEditingController _modelController;
  late final TextEditingController _apiKeyController;
  bool _isSaving = false;
  bool _obscureApiKey = true;

  @override
  void initState() {
    super.initState();
    final current = widget.config.current;
    _urlController = TextEditingController(text: current.baseUrl);
    _modelController = TextEditingController(text: current.model);
    _apiKeyController = TextEditingController(text: current.apiKey);
  }

  @override
  void dispose() {
    _urlController.dispose();
    _modelController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  InputDecoration _fieldDecoration({
    required String label,
    required String hint,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: CColors.accent),
      hintText: hint,
      suffixIcon: suffixIcon,
      enabledBorder: OutlineInputBorder(
        borderSide: BorderSide(color: CColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderSide: BorderSide(color: CColors.accent, width: 2),
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
      ),
    );
  }

  String _statusLabel(RemoteAiSettings settings) {
    if (settings.useRemoteDirectly) {
      return settings.isConfigured ? 'Direct (Aktif)' : 'Direct (Belum lengkap)';
    }
    if (settings.fallbackToRemote) {
      return settings.isConfigured ? 'Fallback (Aktif)' : 'Fallback (Belum lengkap)';
    }
    return settings.isConfigured ? 'Siap' : 'Nonaktif';
  }

  Future<void> _save() async {
    if (_isSaving || !(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() => _isSaving = true);
    try {
      await widget.config.saveCredentials(
        baseUrl: _urlController.text,
        model: _modelController.text,
        apiKey: _apiKeyController.text,
      );
      final updated = widget.config.current;
      _urlController.text = updated.baseUrl;
      _modelController.text = updated.model;
      _apiKeyController.text = updated.apiKey;
      if (!mounted) {
        return;
      }
      _showMessage('Konfigurasi Remote AI disimpan.');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _reset() async {
    if (_isSaving) {
      return;
    }

    setState(() => _isSaving = true);
    try {
      await widget.config.reset();
      final current = widget.config.current;
      _urlController.text = current.baseUrl;
      _modelController.text = current.model;
      _apiKeyController.text = current.apiKey;
      if (!mounted) {
        return;
      }
      _showMessage('Konfigurasi Remote AI direset ke default.');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return CContainer(
      child: Form(
        key: _formKey,
        child: ValueListenableBuilder<RemoteAiSettings>(
          valueListenable: widget.config.notifier,
          builder: (context, settings, _) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'Remote AI model',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: CColors.text,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _statusLabel(settings),
                      style: TextStyle(
                        fontSize: 12,
                        color: CColors.textGray,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Expanded(child: Text('Use Remote AI directly')),
                    Switch(
                      activeThumbColor: CColors.accent,
                      value: settings.useRemoteDirectly,
                      onChanged: _isSaving
                          ? null
                          : (value) => widget.config.setModes(
                              useRemoteDirectly: value,
                            ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Fallback to Remote AI',
                        style: TextStyle(
                          color: settings.useRemoteDirectly
                              ? CColors.textGray
                              : CColors.text,
                        ),
                      ),
                    ),
                    Switch(
                      activeThumbColor: CColors.accent,
                      value: settings.fallbackToRemote,
                      onChanged: _isSaving || settings.useRemoteDirectly
                          ? null
                          : (value) => widget.config.setModes(
                              fallbackToRemote: value,
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _urlController,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => setState(() {}),
                  decoration: _fieldDecoration(
                    label: 'API Base URL',
                    hint: RemoteAiSettings.defaultBaseUrl,
                  ),
                  validator: (value) => BaseUrlConfig.validate(value ?? ''),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      label: Text(
                        'OpenRouter',
                        style: TextStyle(
                          color:
                              _urlController.text ==
                                  RemoteAiSettings.defaultBaseUrl
                              ? Colors.white
                              : Colors.black,
                        ),
                      ),
                      backgroundColor:
                          _urlController.text == RemoteAiSettings.defaultBaseUrl
                          ? CColors.accent
                          : Colors.white,
                      side: BorderSide(color: CColors.border),
                      onPressed: _isSaving
                          ? null
                          : () => setState(() {
                              _urlController.text =
                                  RemoteAiSettings.defaultBaseUrl;
                              _formKey.currentState?.validate();
                            }),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _modelController,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: _fieldDecoration(
                    label: 'Model ID',
                    hint: 'e.g. nvidia/nemotron-3.5-super-vl',
                  ),
                  validator: (value) {
                    final needsRemote =
                        settings.useRemoteDirectly || settings.fallbackToRemote;
                    if (needsRemote && (value == null || value.trim().isEmpty)) {
                      return 'Model ID wajib diisi jika Remote AI aktif.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _apiKeyController,
                  obscureText: _obscureApiKey,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: _fieldDecoration(
                    label: 'API Key',
                    hint: 'sk-or-v1-...',
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureApiKey
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () =>
                          setState(() => _obscureApiKey = !_obscureApiKey),
                    ),
                  ),
                  validator: (value) {
                    final needsRemote =
                        settings.useRemoteDirectly || settings.fallbackToRemote;
                    if (needsRemote && (value == null || value.trim().isEmpty)) {
                      return 'API Key wajib diisi jika Remote AI aktif.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isSaving ? null : _reset,
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: CColors.border),
                        ),
                        child: const Text(
                          'Reset',
                          style: TextStyle(color: Colors.black),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: CColors.accent,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _isSaving ? null : _save,
                        child: const Text('Simpan'),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
