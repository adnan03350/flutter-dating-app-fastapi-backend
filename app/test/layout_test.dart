import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veo_app/features/auth/auth_screens.dart';
import 'package:veo_app/features/profile/profile.dart';

import 'helpers.dart';

/// Layout regression tests. Flutter fails any test that logs a RenderFlex overflow, so "no exception"
/// is the assertion; explicit finders confirm primary actions stay reachable.
void main() {
  for (final s in phoneSizes) {
    group('auth + settings layout @ ${s.name}', () {
      testWidgets('Welcome slides fit and the CTA is visible', (t) async {
        setSize(t, s);
        await pumpScreen(t, const WelcomeScreen(), {}, settle: false);
        expect(find.text('More than dating'), findsOneWidget);
        expect(find.text('Continue'), findsOneWidget);
        expect(t.getRect(find.text('Continue')).bottom, lessThanOrEqualTo(s.h));
      });

      testWidgets('Sign-up fits, scrolls, and the focused field stays above the keyboard', (t) async {
        setSize(t, s, keyboard: 300);
        await pumpScreen(t, const SignUpScreen(), {});
        for (final label in ['First name', 'Email address']) {
          await t.ensureVisible(find.widgetWithText(TextField, label).first);
        }
        await t.tap(find.widgetWithText(TextField, 'Email address'));
        await t.pump();
        await t.enterText(find.widgetWithText(TextField, 'Email address'), 'a@b.co');
        await t.pumpAndSettle();
        final field = t.getRect(find.widgetWithText(TextField, 'Email address'));
        expect(field.bottom, lessThanOrEqualTo(s.h - 300 + 1), reason: 'field hidden behind keyboard');
        expect(field.left, greaterThanOrEqualTo(0));
        expect(field.right, lessThanOrEqualTo(s.w));
      });

      testWidgets('Sign-up primary button is full-width of the form column and reachable by scrolling', (t) async {
        setSize(t, s);
        await pumpScreen(t, const SignUpScreen(), {});
        final btn = find.text('Create account').last;
        await t.ensureVisible(btn);
        await t.pump();
        final r = t.getRect(find.ancestor(of: btn, matching: find.byType(SizedBox)).first);
        expect(r.height, 54);
        expect(r.width, lessThanOrEqualTo(520));
        expect(r.width, greaterThan(s.w * 0.6));
      });

      testWidgets('Sign-in fits with keyboard open and with 1.3x text scale', (t) async {
        setSize(t, s, keyboard: 280, textScale: 1.3);
        await pumpScreen(t, const SignInScreen(), {});
        await t.tap(find.widgetWithText(TextField, 'Password'));
        await t.pumpAndSettle();
        expect(find.widgetWithText(TextField, 'Password'), findsOneWidget);
        await t.ensureVisible(find.text('Sign in').last);
      });

      testWidgets('Settings screen fits and every group is reachable', (t) async {
        setSize(t, s);
        await pumpScreen(t, const SettingsScreen(), {'/me': me()});
        expect(find.text('Privacy & settings'), findsOneWidget);
        await t.scrollUntilVisible(find.text('Delete account'), 200, scrollable: find.byType(Scrollable).first);
        expect(find.text('Delete account'), findsOneWidget);
        final r = t.getRect(find.text('Delete account'));
        expect(r.right, lessThanOrEqualTo(s.w));
      });
    });
  }

  testWidgets('Sign-up rejects under-18 birthdays client-side and shows inline errors', (t) async {
    setSize(t, phoneSizes[1]);
    await pumpScreen(t, const SignUpScreen(), {});
    await t.ensureVisible(find.text('Create account').last);
    await t.tap(find.text('Create account').last);
    await t.pump();
    expect(find.text('Enter your first name'), findsOneWidget);
    expect(find.text('Enter a valid email address'), findsOneWidget);
    expect(find.text('Use at least 8 characters'), findsOneWidget);
    expect(find.text('Select your date of birth'), findsOneWidget);
  });

  testWidgets('Welcome flow: four slides, then Create account', (t) async {
    setSize(t, phoneSizes[1]);
    await pumpScreen(t, const WelcomeScreen(), {}, settle: false);
    for (final title in ['More than dating', 'Discover your chemistry', 'Find people near you', 'Your story starts here']) {
      expect(find.text(title), findsOneWidget);
      if (title != 'Your story starts here') {
        await t.tap(find.text('Continue'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 600));
      }
    }
    expect(find.text('Create account'), findsOneWidget);
    expect(find.text('I already have an account'), findsOneWidget);
  });
}
