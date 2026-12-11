class ChatMessage {
  final String text;
  final bool isUser;
  final String modelo;
  final String timestamp;

  ChatMessage({
    required this.text,
    required this.isUser,
    this.modelo = '',
    required this.timestamp,
  });

  Map<String, dynamic> toMap() {
    return {
      'text': text,
      'isUser': isUser,
      'modelo': modelo,
      'timestamp': timestamp,
    };
  }

  factory ChatMessage.fromMap(Map<String, dynamic> map) {
    return ChatMessage(
      text: map['text'] ?? '',
      isUser: map['isUser'] ?? false,
      modelo: map['modelo'] ?? '',
      timestamp: map['timestamp'] ?? '',
    );
  }
}
