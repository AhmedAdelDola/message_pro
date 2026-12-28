typedef ForwardSource = ({
  int accountId,
  int inboxId,
  int conversationId,
  int messageId,
});

class ForwardTarget {
  final int id;
  final String name, inbox, phone;
  final bool available;

  const ForwardTarget({
    required this.id,
    required this.name,
    required this.inbox,
    required this.available,
    this.phone = '',
  });

  factory ForwardTarget.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! int || id <= 0) throw const FormatException('Invalid target');
    return ForwardTarget(
      id: id,
      name: (json['name'] as String?)?.trim() ?? '',
      inbox: (json['inbox_name'] as String?)?.trim() ?? '',
      phone: (json['phone_number'] as String?)?.trim() ?? '',
      available: json['available'] == true,
    );
  }

  String get label =>
      name.isNotEmpty ? name : (phone.isNotEmpty ? phone : '#$id');
}

typedef ForwardPage = ({List<ForwardTarget> targets, bool hasMore});

enum ForwardFailure { unavailable, network, unexpected }
