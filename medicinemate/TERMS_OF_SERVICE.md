# MedicineMate Terms of Service

- **Version:** 1.0
- **Publisher:** Abu Talha (individual developer)
- **Effective date:** 22 December 2026 (2026-12-22)
- **Support:** [at2400793@gmail.com](mailto:at2400793@gmail.com)

These Terms apply to your use of MedicineMate from the effective date shown
above. They describe the app and its limitations without identifying a legal
jurisdiction or making a claim about a company, certification, or regulatory
status.

## 1. Eligibility and accounts

MedicineMate is intended only for people aged 18 or older. Do not create an
account if you are under 18.

Account creation and sign-in support Google Sign-In and email/password through Firebase Authentication. Keep your sign-in credentials secure and provide accurate profile information. Email/password accounts must complete the app's email-verification step before accessing protected features. Password-reset requests are handled through Firebase Authentication. You are responsible for activity performed through your account, to the extent permitted by applicable law. Reauthentication with the linked provider may be required for sensitive actions such as account deletion.

Creating an account requires explicit acceptance of the current Terms and
acknowledgement of the current Privacy Policy. The app records the accepted
versions, configured policy URLs, and server-generated timestamps. Registration is available only when the current policy versions and public URLs are configured in the app and the required acceptance is completed. Existing accounts may be asked to review and accept updated policies before accessing protected features.

## 2. Service description

Depending on the app version, device, permissions, and service configuration,
MedicineMate provides tools to:

- Record medicines, schedules, stock, refills, dose history, and appointments.
- Store prescription records and images and review text extracted by OCR.
- Record fitness, sleep, nutrition, and other wellness information.
- Create summaries and PDF health reports from records you choose.
- Manage emergency contacts and optional emergency medical information.
- Schedule local reminders and, when enabled and supported, register for
  Firebase Messaging.
- Look up medicine-label information from openFDA and receive limited,
  predefined app-support responses.

## 3. Health information is not medical care

MedicineMate is not a healthcare provider, doctor, pharmacist, pharmacy,
emergency service, or substitute for professional care. The app does not
diagnose conditions, prescribe medicines, or determine a complete treatment
plan.

Medicine records, calculations, reminders, OCR, reports, interaction lookups,
and app-support responses may be incomplete, delayed, or inaccurate. The
interaction checker searches public drug-label text; it does not establish that
a medicine combination is safe or prove that no interaction exists. Review
prescription OCR and all entered schedules. Verify treatment questions and
medicine instructions with a qualified healthcare professional.

Reminders depend on device settings, permissions, network conditions, and
operating-system behavior. They can be delayed or fail. Do not rely on them as
your only method of managing medicines or appointments.

## 4. AI and informational features

The default assistant uses local, predefined app-support answers. It is not a
general-purpose or clinical AI service. A separate medicine-information
backend is disabled by default and restricted by the app to a local development
configuration. If an operator explicitly enables that development path, a
question, medicine name, and retrieved label passages may be sent to a configured
AI provider. No production OpenAI configuration or request has been verified.

A separate medicine-image analysis path also exists for development. It is
disabled by default and requires local privacy review and explicit confirmation
before an edited image is sent to a local development backend and OpenAI. It
must not be used with prescriptions, patient labels, or images containing
identifying information. The feature does not identify a tablet or confirm
that a medicine is safe to use.

Any generated or retrieved information is informational only. Do not use it as
a diagnosis, prescription, or substitute for advice from a qualified
professional.

## 5. Emergency and SOS limitations

MedicineMate does not dispatch an ambulance, police, hospital, or other
emergency service, and does not automatically send an SOS alert.
The SOS area can help you open the device dialer or prepare an editable message
for an emergency contact after confirmation. The app does not place calls or
send SMS messages itself. You choose whether to continue in the device app.

For urgent or life-threatening situations, contact local emergency services
directly. Confirm that any saved emergency number is appropriate for your
location.

## 6. User responsibilities

Do not upload or share another person's health information unless you have
authority to do so. You are responsible for checking the accuracy of information
you enter and for reviewing any report before exporting or sharing it.

## 7. Privacy and third-party services

The Privacy Policy describes the information the app handles and its intended
processing. MedicineMate uses Firebase services and may use device services,
Health Connect, Google ML Kit, openFDA, and user-selected printing or sharing
destinations. Optional development-only AI processing is described in the
Privacy Policy. Each third-party service has its own availability and terms.

If you export, print, or share a report, the selected device application,
printer, or destination may store or further disclose the report. You are
responsible for reviewing what it contains and choosing a destination.

## 8. Acceptable use

Use the app only for lawful purposes and only with accounts and information you
are authorized to use. Do not:

- Attempt to access another person's account or data, or bypass security
  controls.
- Interfere with the app, Firebase, or other services.
- Impersonate another person or submit unlawful content.
- Misrepresent app-generated information as a professional diagnosis,
  prescription, or verified safety assessment.

## 9. Availability and changes

The app depends on Firebase, Google platform services, device capabilities,
permissions, network access, and external information sources. Features may be
unavailable, changed, or discontinued because of maintenance, provider
outages, technical limitations, security needs, or legal requirements. No
service-level uptime or notification-delivery commitment is made.

The publisher may update these Terms. A new version and effective date will be
published for material changes. The app may require renewed consent when the
configured version, effective date, or policy URL changes.

## 10. Suspension, termination, and deletion

The publisher may restrict or suspend access where reasonably necessary for
security, misuse, service operation, or legal requirements, subject to
applicable law. You may stop using the app and request account deletion through
the available in-app flow.

Account deletion requires reauthentication with the sign-in provider linked to the account (Google reauthentication for Google accounts or the current password for email/password accounts). The app attempts to remove account-scoped records and files, local account preferences and pending dose actions, reminders, messaging registration, and the Firebase Authentication account. Cleanup can fail partway through and may require retry. Provider
backups, local device caches, already delivered notifications, and copies
exported or shared outside the app may remain.

The separate Clear Health Data action removes supported health records while
retaining the account, profile, emergency contacts, and settings. The current
implementation does not explicitly clear the local pending-dose queue in this
action; queued actions may synchronize later. The Privacy Policy explains this
limitation.

## 11. Disclaimer and liability limitations

To the extent permitted by applicable law, the service is provided as available,
without a guarantee that it will be uninterrupted, error-free, or suitable for
a particular purpose. The publisher does not guarantee the accuracy or
completeness of user-entered records, calculations, OCR, public drug-label
information, reminders, or reports.

Nothing in these Terms excludes or limits a right or liability that cannot
lawfully be excluded or limited. Any further warranty disclaimer or limitation
of liability is not stated here. No jurisdiction-specific provision is
asserted.

## 12. Publisher and contact

MedicineMate is published by Abu Talha, an individual developer. No public
home address is included in these Terms.

For support, contact [at2400793@gmail.com](mailto:at2400793@gmail.com).
For privacy matters, see the contact information in the [Privacy
Policy](./PRIVACY_POLICY.md).
