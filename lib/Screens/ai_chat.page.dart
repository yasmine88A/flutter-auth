import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class AIChatPage extends StatefulWidget {
  const AIChatPage({super.key});

  @override
  State<AIChatPage> createState() => _AIChatPageState();
}

class _AIChatPageState extends State<AIChatPage> {
  final TextEditingController _questionController =
      TextEditingController();

  // Messages avec leurs sources documentaires
  final List<Map<String, dynamic>> _messages = [];

  bool _isLoading = false;
  bool _isUploading = false;

  // Documents sélectionnés : identifiant -> nom du fichier.
  final Map<String, String> _selectedDocuments = {};
  static const int _maxFileSize = 40 * 1024 * 1024;
  final String apiUrl = 'http://127.0.0.1:8000/chat';
  final String uploadUrl = 'http://127.0.0.1:8000/upload';

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // Choisir les pages PDF à analyser visuellement (facultatif).
  Future<String?> _chooseVisualPages() async {
    var pages = '';
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Analyse du PDF'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Pour analyser les images ou les schémas, indiquez une ou deux pages séparées par une virgule.'),
            const SizedBox(height: 12),
            TextField(
              onChanged: (value) => pages = value,
              decoration: const InputDecoration(
                labelText: 'Pages à analyser',
                hintText: 'Ex. 1,3',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, ''),
            child: const Text('Texte seul'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, pages.trim()),
            child: const Text('Importer'),
          ),
        ],
      ),
    );
  }

  Future<void> uploadDocument() async {
    if (_isLoading || _isUploading) return;
    setState(() => _isUploading = true);

    try {
      // API file_picker 13.x, compatible Web et Android.
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'txt'],
      );

      if (!mounted || file == null) return;

      final size = await file.length();
      if (!mounted) return;
      if (size != null && size > _maxFileSize) {
        _showMessage('Fichier trop volumineux (40 Mo maximum).');
        return;
      }

      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty || bytes.length > _maxFileSize) {
        _showMessage('Le fichier doit contenir entre 1 octet et 40 Mo.');
        return;
      }

      String visualPages = '';
      if (file.name.toLowerCase().endsWith('.pdf')) {
        final choice = await _chooseVisualPages();
        if (!mounted || choice == null) return;
        visualPages = choice;
        if (visualPages.isNotEmpty &&
            !RegExp(r'^[1-9][0-9]*(\s*,\s*[1-9][0-9]*)?$').hasMatch(visualPages)) {
          _showMessage('Indiquez une ou deux pages valides, par exemple 1,3.');
          return;
        }
      }

      final request = http.MultipartRequest('POST', Uri.parse(uploadUrl));
      request.fields['visual_pages'] = visualPages;
      request.files.add(http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: file.name,
      ));

      final response = await request.send()
          .then((streamed) => http.Response.fromStream(streamed))
           .timeout(visualPages.isEmpty
              ? const Duration(seconds: 300)
              : const Duration(minutes: 30));

      if (!mounted) return;

      if (response.statusCode != 200) {
        String detail = 'Erreur importation : ${response.statusCode}';
        try {
          final data = jsonDecode(utf8.decode(response.bodyBytes));
          if (data is Map && data['detail'] is String) {
            detail = data['detail'] as String;
          }
        } catch (_) {
          // Conserver le message HTTP si le corps n'est pas du JSON.
        }
        _showMessage(detail);
        return;
      }

      final data = jsonDecode(utf8.decode(response.bodyBytes));
      final id = data['document_id'];
      if (id is! String || id.isEmpty) {
        throw const FormatException('document_id manquant');
      }

      setState(() {
        _selectedDocuments[id] = file.name;
      });
      final visualCount = data['visual_pages'];
      _showMessage(visualPages.isEmpty
          ? 'Document indexé : ${file.name}'
          : 'Document indexé : ${file.name} — $visualCount page(s) visuelle(s).');
    } catch (e) {
      if (!mounted) return;
      _showMessage('Impossible d’importer le document.');
      debugPrint('Upload error: $e');
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> sendQuestion() async {
    final question = _questionController.text.trim();

    if (question.isEmpty || _isLoading || _isUploading) return;

    setState(() {
      _messages.add({
        'role': 'user',
        'content': question,
      });

      _isLoading = true;
      _questionController.clear();
    });

    try {
      final response = await http.post(
        Uri.parse(apiUrl),
        headers: {
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'question': question,
          'document_ids': _selectedDocuments.keys.toList(),
        }),
      ).timeout(const Duration(seconds: 150));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = jsonDecode(
          utf8.decode(response.bodyBytes),
        );

        // Récupérer les sources retournées par FastAPI
        final sources = (data['sources'] as List? ?? [])
            .map((source) => source.toString())
            .toList();

        setState(() {
          _messages.add({
            'role': 'assistant',
            'content': data['answer'].toString(),
            'sources': sources,
          });
        });
      } else {
        setState(() {
          _messages.add({
            'role': 'error',
            'content':
                'Erreur serveur : ${response.statusCode}',
          });
        });
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _messages.add({
          'role': 'error',
          'content':
              'Impossible de communiquer avec FastAPI.',
        });
      });

      debugPrint('Chat error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _questionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.purple,
        foregroundColor: Colors.white,
        centerTitle: true,
        title: const Text(
          'AI Chat',
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_selectedDocuments.isNotEmpty)
              SizedBox(
                height: 60,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final entry in _selectedDocuments.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Center(
                          child: InputChip(
                            avatar: const Icon(Icons.description,
                                color: Colors.purple, size: 18),
                            label: Text(entry.value),
                            onDeleted: _isLoading || _isUploading
                                ? null
                                : () => setState(() {
                                    _selectedDocuments.remove(entry.key);
                                  }),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: _messages.isEmpty
                  ? const Center(
                      child: Column(
                        mainAxisAlignment:
                            MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.smart_toy_outlined,
                            size: 80,
                            color: Colors.purple,
                          ),
                          SizedBox(height: 15),
                          Text(
                            'Welcome to EMSI AI Chat!',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: Colors.purple,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          SizedBox(height: 10),
                          Text(
                            'Ask questions about your documents.',
                            textAlign: TextAlign.center,
                          ),
                          Text('Powered by Llama 3.2'),
                          Text('RAG with ChromaDB'),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(15),
                      itemCount: _messages.length,
                      itemBuilder: (context, index) {
                        final message = _messages[index];

                        final isUser =
                            message['role'] == 'user';

                        final isError =
                            message['role'] == 'error';

                        // Sources associées à ce message
                        final sources =
                            message['sources']
                                as List<String>? ??
                            [];

                        return Align(
                          alignment: isUser
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            constraints:
                                const BoxConstraints(
                              maxWidth: 600,
                            ),
                            margin:
                                const EdgeInsets.symmetric(
                              vertical: 6,
                            ),
                            padding:
                                const EdgeInsets.all(15),
                            decoration: BoxDecoration(
                              color: isUser
                                  ? Colors.purple
                                  : isError
                                      ? Colors.red.shade100
                                      : Colors.purple.shade50,
                              borderRadius:
                                  BorderRadius.circular(15),
                            ),

                            // Réponse et sources documentaires
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment:
                                  CrossAxisAlignment.start,
                              children: [
                                Text(
                                  message['content']
                                          ?.toString() ??
                                      '',
                                  style: TextStyle(
                                    color: isUser
                                        ? Colors.white
                                        : Colors.black87,
                                    fontSize: 16,
                                  ),
                                ),

                                // Afficher uniquement les
                                // sources disponibles
                                if (sources.isNotEmpty) ...[
                                  const SizedBox(height: 15),

                                  const Divider(
                                    color: Colors.purple,
                                  ),

                                  const Text(
                                    'Sources consultées :',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight:
                                          FontWeight.bold,
                                      color: Colors.purple,
                                    ),
                                  ),

                                  const SizedBox(height: 10),

                                  for (final source in sources)
                                    Padding(
                                      padding:
                                          const EdgeInsets.only(
                                        bottom: 8,
                                      ),
                                      child: Row(
                                        mainAxisSize:
                                            MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Icon(
                                            Icons.description,
                                            size: 20,
                                            color: Colors.purple,
                                          ),

                                          const SizedBox(
                                            width: 8,
                                          ),

                                          Flexible(
                                            child: Text(
                                              source,
                                              style:
                                                  const TextStyle(
                                                fontSize: 14,
                                                color:
                                                    Colors.black87,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),

            if (_isUploading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.purple,
                      ),
                    ),
                    SizedBox(width: 10),
                    Flexible(child: Text('Importation / analyse du document...')),
                  ],
                ),
              ),
            if (_isLoading)
              const Padding(
                padding: EdgeInsets.all(15),
                child: Row(
                  mainAxisAlignment:
                      MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.purple,
                      ),
                    ),
                    SizedBox(width: 10),
                    Text('AI is thinking...'),
                  ],
                ),
              ),

            Padding(
              padding: const EdgeInsets.all(15),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Importer un PDF ou TXT',
                    onPressed: _isLoading || _isUploading
                        ? null
                        : uploadDocument,
                    color: Colors.purple,
                    icon: const Icon(Icons.attach_file),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _questionController,
                      onSubmitted: (_) => sendQuestion(),
                      decoration: InputDecoration(
                        hintText: 'Type your question...',
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(15),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(width: 10),

                  IconButton(
                    onPressed:
                        _isLoading || _isUploading ? null : sendQuestion,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.purple,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.all(18),
                    ),
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
