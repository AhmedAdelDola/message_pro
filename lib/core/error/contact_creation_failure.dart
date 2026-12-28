import 'failures.dart';

enum ContactIssue {
  restrictedPhone,
  takenPhone,
  legacyDuplicate,
  invalidPhone,
  invalidEmail,
  invalidName,
  invalidForm,
}

class ContactCreationFailure extends Failure {
  final ContactIssue issue;

  const ContactCreationFailure(this.issue) : super('Contact validation failed');

  // Never keep the response, which can contain inaccessible contact data.
  factory ContactCreationFailure.from422(Object? body) {
    final data = body is Map ? body : const {};
    final code = data['code'];
    final attributes = data['attributes'];
    bool has(String name) => switch (attributes) {
      List fields => fields.contains(name),
      Map fields => fields.containsKey(name),
      _ => attributes == name,
    };

    final issue = switch (code) {
      'contact_phone_taken_restricted' => ContactIssue.restrictedPhone,
      'contact_phone_taken' => ContactIssue.takenPhone,
      null || ''
          when data['message'] == 'Phone number has already been taken' =>
        ContactIssue.legacyDuplicate,
      _ when has('phone_number') => ContactIssue.invalidPhone,
      _ when has('email') => ContactIssue.invalidEmail,
      _ when has('name') => ContactIssue.invalidName,
      _ => ContactIssue.invalidForm,
    };
    return ContactCreationFailure(issue);
  }

  @override
  List<Object?> get props => [issue];
}
