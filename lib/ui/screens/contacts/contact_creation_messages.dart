import '../../../core/error/contact_creation_failure.dart';

extension ContactCreationMessages on ContactIssue {
  String localized(bool arabic) => switch (this) {
    ContactIssue.restrictedPhone =>
      arabic
          ? 'الرقم مسجّل بالفعل. تواصل مع مدير الفريق لإتاحة الوصول لجهة الاتصال.'
          : 'This number is already registered. Contact your team manager to request access to this contact.',
    ContactIssue.takenPhone =>
      arabic
          ? 'الرقم مسجّل بالفعل. ابحث عنه في جهات الاتصال.'
          : 'This number is already registered. Search for it in Contacts.',
    ContactIssue.legacyDuplicate =>
      arabic
          ? 'الرقم مسجّل بالفعل. لو مش ظاهر عندك، تواصل مع مدير الفريق.'
          : 'This number is already registered. If you can’t see it, contact your team manager.',
    ContactIssue.invalidPhone =>
      arabic
          ? 'تحقّق من رقم الهاتف وكود الدولة.'
          : 'Check the phone number and country code.',
    ContactIssue.invalidEmail =>
      arabic ? 'تحقّق من البريد الإلكتروني.' : 'Check the email address.',
    ContactIssue.invalidName =>
      arabic ? 'تحقّق من اسم جهة الاتصال.' : 'Check the contact name.',
    ContactIssue.invalidForm =>
      arabic
          ? 'تعذّر حفظ جهة الاتصال. راجع البيانات وحاول مرة أخرى.'
          : 'Could not save the contact. Check the details and try again.',
  };
}
