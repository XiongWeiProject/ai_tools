import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const AiCopyToolApp());
}

class AiCopyToolApp extends StatelessWidget {
  const AiCopyToolApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AI 文案生成工具',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: const CopyGeneratorPage(),
    );
  }
}

class CopyGeneratorPage extends StatefulWidget {
  const CopyGeneratorPage({super.key});

  @override
  State<CopyGeneratorPage> createState() => _CopyGeneratorPageState();
}

class _CopyGeneratorPageState extends State<CopyGeneratorPage> {
  /// 构建时可通过 `--dart-define=DEEPSEEK_API_KEY=...`（兼容 DASHSCOPE_API_KEY）或
  /// Android `local.properties` 中的 `dart-defines` 注入。
  static const String _dashScopeApiKeyFromEnv =
      String.fromEnvironment('DASHSCOPE_API_KEY', defaultValue: '');
  static const String _deepSeekApiKeyFromEnv =
      String.fromEnvironment('DEEPSEEK_API_KEY', defaultValue: '');

  /// 可选：如 `https://api.deepseek.com/v1`（兼容 OpenAI）
  static const String _dashScopeApiBaseFromEnv =
      String.fromEnvironment('DASHSCOPE_API_BASE', defaultValue: '');
  static const String _deepSeekApiBaseFromEnv =
      String.fromEnvironment('DEEPSEEK_API_BASE', defaultValue: '');

  final TextEditingController _topicController = TextEditingController();
  final List<String> _generatedCopies = <String>[];
  final List<CopyHistoryItem> _historyItems = <CopyHistoryItem>[];

  String _selectedTone = '专业';
  String _selectedScene = '小红书';
  bool _isLoading = false;
  bool _includeEmoji = true;
  bool _includeCta = true;
  int _copyCount = 3;
  int _lengthMin = 40;
  int _lengthMax = 90;
  String _lastErrorMessage = '';

  String _apiBaseUrl = 'https://api.deepseek.com/v1';
  String _apiKey = '';
  String _modelName = 'deepseek-chat';

  static const String _kHistoryKey = 'copyHistory';

  static const List<String> _toneOptions = <String>[
    '专业',
    '轻松',
    '热血',
    '高端',
    '温暖',
  ];

  static const List<String> _sceneOptions = <String>[
    '小红书',
    '抖音',
    '朋友圈',
    '公众号',
    '电商详情页',
  ];

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<String> savedHistory = prefs.getStringList(_kHistoryKey) ?? <String>[];
    final String savedKey = _normalizeApiKey(prefs.getString('apiKey') ?? '');
    final String fromEnv = _normalizeApiKey(
      _deepSeekApiKeyFromEnv.isNotEmpty
          ? _deepSeekApiKeyFromEnv
          : _dashScopeApiKeyFromEnv,
    );
    setState(() {
      final String baseFromEnv = _normalizeBaseUrl(
        _deepSeekApiBaseFromEnv.isNotEmpty
            ? _deepSeekApiBaseFromEnv
            : _dashScopeApiBaseFromEnv,
      );
      final String? rawUrl = prefs.getString('apiBaseUrl');
      if (baseFromEnv.isNotEmpty) {
        _apiBaseUrl = baseFromEnv;
      } else if (rawUrl != null && rawUrl.trim().isNotEmpty) {
        _apiBaseUrl = _normalizeBaseUrl(rawUrl);
      } else {
        _apiBaseUrl = _normalizeBaseUrl(_apiBaseUrl);
      }
      // 编译期注入了密钥时优先使用（与 android/local.properties 中 dart-defines 一致）
      _apiKey = fromEnv.isNotEmpty ? fromEnv : savedKey;
      _modelName = (prefs.getString('modelName') ?? _modelName).trim();
      _historyItems
        ..clear()
        ..addAll(savedHistory.map(CopyHistoryItem.fromStorage).toList());
    });
  }

  static String _normalizeBaseUrl(String raw) {
    String s = raw.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  /// 去掉首尾空白；若误粘贴了 `Bearer sk-...` 则去掉重复的 Bearer 前缀（仍用 HTTP Bearer 头发送）。
  static String _normalizeApiKey(String raw) {
    String k = raw.trim();
    final RegExp bearerPrefix = RegExp(r'^Bearer\s+', caseSensitive: false);
    if (bearerPrefix.hasMatch(k)) {
      k = k.replaceFirst(bearerPrefix, '').trim();
    }
    return k;
  }

  static String _formatHttpError(int statusCode, String body) {
    final String trimmed = body.trim();
    if (trimmed.isEmpty) {
      return 'HTTP $statusCode，响应体为空';
    }
    try {
      final Object? decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final Object? err = decoded['error'];
        if (err is Map<String, dynamic>) {
          final String? msg = err['message']?.toString();
          final String? code = err['code']?.toString();
          if (msg != null && msg.isNotEmpty) {
            return 'HTTP $statusCode${code != null && code.isNotEmpty ? '（$code）' : ''}：$msg';
          }
        }
        final String? topCode = decoded['code']?.toString();
        final String? msg = decoded['message']?.toString();
        if (msg != null && msg.isNotEmpty) {
          return 'HTTP $statusCode${topCode != null && topCode.isNotEmpty ? '（$topCode）' : ''}：$msg';
        }
      }
    } catch (_) {
      /* 非 JSON，用原文 */
    }
    final String snippet =
        trimmed.length > 280 ? '${trimmed.substring(0, 280)}…' : trimmed;
    return 'HTTP $statusCode：$snippet';
  }

  Future<void> _saveSettings({
    required String apiBaseUrl,
    required String apiKey,
    required String modelName,
  }) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String url = _normalizeBaseUrl(apiBaseUrl);
    final String key = _normalizeApiKey(apiKey);
    final String model = modelName.trim();
    await prefs.setString('apiBaseUrl', url);
    await prefs.setString('apiKey', key);
    await prefs.setString('modelName', model);
    setState(() {
      _apiBaseUrl = url;
      _apiKey = key;
      _modelName = model;
    });
  }

  Future<void> _saveHistory() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<String> encoded = _historyItems
        .map((CopyHistoryItem item) => item.toStorage())
        .toList();
    await prefs.setStringList(_kHistoryKey, encoded);
  }

  Future<void> _openSettingsDialog() async {
    final BuildContext rootContext = context;
    final TextEditingController baseUrlController =
        TextEditingController(text: _apiBaseUrl);
    final TextEditingController apiKeyController =
        TextEditingController(text: _apiKey);
    final TextEditingController modelController =
        TextEditingController(text: _modelName);

    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('DeepSeek API 设置'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      baseUrlController.text = 'https://api.deepseek.com/v1';
                      modelController.text = 'deepseek-chat';
                    },
                    icon: const Icon(Icons.bolt),
                    label: const Text('恢复 DeepSeek 默认配置'),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: baseUrlController,
                  decoration: const InputDecoration(
                    labelText: 'Base URL',
                    hintText: 'https://api.deepseek.com/v1',
                    border: OutlineInputBorder(),
                    helperText: 'DeepSeek 官方 OpenAI 兼容地址',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: apiKeyController,
                  decoration: const InputDecoration(
                    labelText: 'API Key',
                    helperText: '请填写 sk- 开头密钥；不要带 Bearer 前缀',
                    border: OutlineInputBorder(),
                  ),
                  obscureText: true,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: modelController,
                  decoration: const InputDecoration(
                    labelText: '模型名称',
                    hintText: 'deepseek-chat',
                    border: OutlineInputBorder(),
                    helperText: '常用：deepseek-chat、deepseek-reasoner',
                  ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                final String baseUrl = _normalizeBaseUrl(baseUrlController.text);
                final String apiKey = _normalizeApiKey(apiKeyController.text);
                final String model = modelController.text.trim();
                if (baseUrl.isEmpty || apiKey.isEmpty || model.isEmpty) {
                  ScaffoldMessenger.of(rootContext).showSnackBar(
                    const SnackBar(content: Text('请填写完整设置项')),
                  );
                  return;
                }
                Navigator.of(dialogContext).pop();
                await _saveSettings(
                  apiBaseUrl: baseUrl,
                  apiKey: apiKey,
                  modelName: model,
                );
                if (!rootContext.mounted) {
                  return;
                }
                ScaffoldMessenger.of(rootContext).showSnackBar(
                  const SnackBar(content: Text('设置已保存')),
                );
              },
              child: const Text('保存'),
            ),
          ],
        );
      },
    );

    baseUrlController.dispose();
    apiKeyController.dispose();
    modelController.dispose();
  }

  Future<void> _generateCopy() async {
    final String topic = _topicController.text.trim();
    if (topic.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先输入一个主题')),
      );
      return;
    }

    final String apiKey = _normalizeApiKey(_apiKey);
    if (apiKey.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先点击右上角设置 API')),
      );
      return;
    }

    setState(() {
      _isLoading = true;
      _generatedCopies.clear();
      _lastErrorMessage = '';
    });

    final String baseUrl = _normalizeBaseUrl(_apiBaseUrl);
    final Uri uri = Uri.parse('$baseUrl/chat/completions');
    final String prompt = '''
你是一个资深中文营销文案专家。请根据用户信息生成 $_copyCount 条可直接发布的中文文案。
要求：
1. 每条 $_lengthMin-$_lengthMax 字；
2. 风格：$_selectedTone；
3. 场景：$_selectedScene；
4. 主题：$topic；
5. 是否带 emoji：${_includeEmoji ? '是' : '否'}；
6. 是否需要明确行动号召（CTA）：${_includeCta ? '是' : '否'}；
7. 输出格式：每条文案单独一行，不要编号，不要解释。
''';

    try {
      final http.Response response = await http.post(
        uri,
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $apiKey',
        },
        body: jsonEncode(<String, dynamic>{
          'model': _modelName,
          'messages': <Map<String, String>>[
            <String, String>{
              'role': 'system',
              'content': '你只输出可直接使用的中文文案，不要额外说明。',
            },
            <String, String>{
              'role': 'user',
              'content': prompt,
            },
          ],
          'temperature': 0.8,
        }),
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final String detail =
            _formatHttpError(response.statusCode, response.body);
        if (response.statusCode == 401) {
          throw Exception(
            '$detail\n'
            '若密钥无误，请尝试：1）确认 Base URL 为 https://api.deepseek.com/v1；'
            '2）在控制台重新创建 API Key；3）确认模型名称与账号权限一致。',
          );
        }
        if (response.statusCode == 402) {
          throw Exception(
            '$detail\n'
            '含义：当前账号余额不足或已超出免费额度。\n'
            '处理：1）到 DeepSeek 控制台检查并充值；'
            '2）确认当前 Key 绑定的账号与控制台账号一致；'
            '3）重试前可先减少调用频率与生成条数。',
          );
        }
        if (response.statusCode == 403) {
          final String bodyLower = response.body.toLowerCase();
          final bool unpurchased = bodyLower.contains('unpurchased') ||
              bodyLower.contains('accessdenied.unpurchased');
          if (unpurchased) {
            throw Exception(
              '$detail\n'
              '含义：当前账号暂无该模型调用权限或额度不足。\n'
              '处理：1）到平台控制台检查账单与模型可用性；2）在右上角设置切换为已可用模型（如 deepseek-chat）。',
            );
          }
          throw Exception(
            '$detail\n'
            '403 多为权限或策略限制，请到控制台核对模型开通状态与账号权限。',
          );
        }
        throw Exception(detail);
      }

      final Map<String, dynamic> data =
          jsonDecode(response.body) as Map<String, dynamic>;
      final List<dynamic> choices = data['choices'] as List<dynamic>? ?? <dynamic>[];
      if (choices.isEmpty) {
        throw Exception('模型未返回内容');
      }

      final Map<String, dynamic> message =
          choices.first['message'] as Map<String, dynamic>;
      final String content = (message['content'] ?? '').toString().trim();
      final List<String> copies = content
          .split('\n')
          .map((String line) => line.trim())
          .where((String line) => line.isNotEmpty)
          .toList();

      if (copies.isEmpty) {
        throw Exception('返回为空，请重试');
      }

      setState(() {
        _generatedCopies
          ..clear()
          ..addAll(copies.take(_copyCount));
      });

      final CopyHistoryItem historyItem = CopyHistoryItem(
        createdAt: DateTime.now(),
        topic: topic,
        tone: _selectedTone,
        scene: _selectedScene,
        copies: List<String>.from(_generatedCopies),
      );
      _historyItems.insert(0, historyItem);
      if (_historyItems.length > 30) {
        _historyItems.removeRange(30, _historyItems.length);
      }
      await _saveHistory();
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('文案生成成功')),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _lastErrorMessage = error.toString();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('生成失败：$error')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _copyText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制到剪贴板')),
    );
  }

  Future<void> _copyAllText() async {
    if (_generatedCopies.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前没有可复制的文案')),
      );
      return;
    }
    final String merged = _generatedCopies.join('\n\n');
    await Clipboard.setData(ClipboardData(text: merged));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制全部文案')),
    );
  }

  void _clearCurrentResult() {
    setState(() {
      _generatedCopies.clear();
      _lastErrorMessage = '';
    });
  }

  Future<void> _clearHistory() async {
    setState(() {
      _historyItems.clear();
    });
    await _saveHistory();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('历史记录已清空')),
    );
  }

  Future<void> _reuseHistory(CopyHistoryItem item) async {
    setState(() {
      _topicController.text = item.topic;
      _selectedTone = item.tone;
      _selectedScene = item.scene;
      _generatedCopies
        ..clear()
        ..addAll(item.copies);
    });
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已载入历史文案')),
    );
  }

  @override
  void dispose() {
    _topicController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI 文案生成工具'),
        actions: <Widget>[
          IconButton(
            onPressed: _openSettingsDialog,
            tooltip: 'API 设置',
            icon: const Icon(Icons.settings),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: <Widget>[
            Card(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.api),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _apiKey.isEmpty
                            ? '未配置 API，点击右上角设置'
                            : '模型：$_modelName',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _topicController,
              decoration: const InputDecoration(
                labelText: '输入文案主题',
                hintText: '例如：春季上新活动、健身打卡、英语学习',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedTone,
                    decoration: const InputDecoration(
                      labelText: '语气',
                      border: OutlineInputBorder(),
                    ),
                    items: _toneOptions
                        .map((String tone) => DropdownMenuItem<String>(
                              value: tone,
                              child: Text(tone),
                            ))
                        .toList(),
                    onChanged: (String? value) {
                      if (value == null) {
                        return;
                      }
                      setState(() {
                        _selectedTone = value;
                      });
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedScene,
                    decoration: const InputDecoration(
                      labelText: '发布场景',
                      border: OutlineInputBorder(),
                    ),
                    items: _sceneOptions
                        .map((String scene) => DropdownMenuItem<String>(
                              value: scene,
                              child: Text(scene),
                            ))
                        .toList(),
                    onChanged: (String? value) {
                      if (value == null) {
                        return;
                      }
                      setState(() {
                        _selectedScene = value;
                      });
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '生成参数',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: _copyCount,
                            decoration: const InputDecoration(
                              labelText: '文案条数',
                              border: OutlineInputBorder(),
                            ),
                            items: const <DropdownMenuItem<int>>[
                              DropdownMenuItem<int>(value: 2, child: Text('2 条')),
                              DropdownMenuItem<int>(value: 3, child: Text('3 条')),
                              DropdownMenuItem<int>(value: 4, child: Text('4 条')),
                              DropdownMenuItem<int>(value: 5, child: Text('5 条')),
                            ],
                            onChanged: (int? value) {
                              if (value == null) {
                                return;
                              }
                              setState(() {
                                _copyCount = value;
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: _lengthMax,
                            decoration: const InputDecoration(
                              labelText: '长度上限',
                              border: OutlineInputBorder(),
                            ),
                            items: const <DropdownMenuItem<int>>[
                              DropdownMenuItem<int>(value: 60, child: Text('60 字')),
                              DropdownMenuItem<int>(value: 90, child: Text('90 字')),
                              DropdownMenuItem<int>(value: 120, child: Text('120 字')),
                              DropdownMenuItem<int>(value: 150, child: Text('150 字')),
                            ],
                            onChanged: (int? value) {
                              if (value == null) {
                                return;
                              }
                              setState(() {
                                _lengthMax = value;
                                if (_lengthMin > _lengthMax) {
                                  _lengthMin = _lengthMax - 10;
                                }
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('允许带 emoji'),
                      value: _includeEmoji,
                      onChanged: (bool value) {
                        setState(() {
                          _includeEmoji = value;
                        });
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('包含行动号召（CTA）'),
                      value: _includeCta,
                      onChanged: (bool value) {
                        setState(() {
                          _includeCta = value;
                        });
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _isLoading ? null : _generateCopy,
                icon: _isLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome),
                label: Text(_isLoading ? '生成中...' : '生成文案'),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Text(
                  '生成结果',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _generatedCopies.isEmpty ? null : _copyAllText,
                  icon: const Icon(Icons.copy_all),
                  label: const Text('复制全部'),
                ),
                TextButton.icon(
                  onPressed: _generatedCopies.isEmpty ? null : _clearCurrentResult,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('清空'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_lastErrorMessage.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '最近错误：$_lastErrorMessage',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
            SizedBox(
              height: 220,
              child: _generatedCopies.isEmpty
                  ? const Center(
                      child: Text('输入主题后点击“生成文案”'),
                    )
                  : ListView.separated(
                      itemCount: _generatedCopies.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: 10),
                      itemBuilder: (BuildContext context, int index) {
                        final String copy = _generatedCopies[index];
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(copy),
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: () => _copyText(copy),
                                    icon: const Icon(Icons.copy),
                                    label: const Text('复制'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
            Divider(color: Theme.of(context).dividerColor),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Text(
                  '历史记录',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                TextButton(
                  onPressed: _historyItems.isEmpty ? null : _clearHistory,
                  child: const Text('清空历史'),
                ),
              ],
            ),
            SizedBox(
              height: 140,
              child: _historyItems.isEmpty
                  ? const Center(child: Text('暂无历史记录'))
                  : ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _historyItems.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (BuildContext context, int index) {
                        final CopyHistoryItem item = _historyItems[index];
                        return SizedBox(
                          width: 230,
                          child: Card(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => _reuseHistory(item),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      item.topic,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${item.scene} / ${item.tone}',
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                    const SizedBox(height: 8),
                                    Expanded(
                                      child: Text(
                                        item.copies.isEmpty ? '' : item.copies.first,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _formatDate(item.createdAt),
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime dateTime) {
    final String month = dateTime.month.toString().padLeft(2, '0');
    final String day = dateTime.day.toString().padLeft(2, '0');
    final String hour = dateTime.hour.toString().padLeft(2, '0');
    final String minute = dateTime.minute.toString().padLeft(2, '0');
    return '$month-$day $hour:$minute';
  }
}

class CopyHistoryItem {
  CopyHistoryItem({
    required this.createdAt,
    required this.topic,
    required this.tone,
    required this.scene,
    required this.copies,
  });

  final DateTime createdAt;
  final String topic;
  final String tone;
  final String scene;
  final List<String> copies;

  String toStorage() {
    return jsonEncode(<String, dynamic>{
      'createdAt': createdAt.toIso8601String(),
      'topic': topic,
      'tone': tone,
      'scene': scene,
      'copies': copies,
    });
  }

  factory CopyHistoryItem.fromStorage(String raw) {
    final Map<String, dynamic> map = jsonDecode(raw) as Map<String, dynamic>;
    return CopyHistoryItem(
      createdAt: DateTime.tryParse(map['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      topic: map['topic']?.toString() ?? '',
      tone: map['tone']?.toString() ?? '',
      scene: map['scene']?.toString() ?? '',
      copies:
          (map['copies'] as List<dynamic>? ?? <dynamic>[]).map((dynamic item) {
        return item.toString();
      }).toList(),
    );
  }
}
