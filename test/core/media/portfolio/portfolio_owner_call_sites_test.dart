// Phase 403 (9.8, D9) — STRUCTURAL GATE: where a `PortfolioOwner` may be
// built.
//
// LOCKED PRODUCT RULE (user, 2026-10-12): "salon photos only related to the
// salon, not owner or admin or masters". Salon portfolio photos show ONLY on
// salon screens (salon management «Про салон», the public salon profile); the
// master's personal portfolio is separate (phase 621: every master type,
// owner-as-master included); an admin has none.
//
// Nothing at runtime can tell a salon photo rendered on a master profile from
// one rendered on a salon screen — the leak is decided by WHICH owner a screen
// constructs. So this test pins every construction site of both variants in
// `lib/` to an explicit allow-list:
//   • `PortfolioOwner.salon(...)`      — only files under `lib/features/salon/`;
//   • `PortfolioOwner.masterSelf(...)` — only files under
//     `lib/features/master/`, and only where the master
//     `hasPersonalPortfolio` (never an admin).
//
// ADDING A SITE (phases 404 / 405) is a deliberate act: add the file to the
// allow-list below with its count, and — for `masterSelf` — make sure the
// call site is gated on `MasterType.independentMaster`. A reviewer reads
// this diff; that is the point.
//
// Matches the named factories (incl. tear-offs) and direct construction of
// the generated variant classes; ignores comments, the declaring file and
// generated code. Pattern matches such as `final PortfolioOwnerSalon o =>`
// carry no `(` and are not constructions.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _declaringFile = 'lib/core/media/portfolio/portfolio_owner.dart';

/// Allowed `PortfolioOwner.salon` construction sites → occurrence count.
const Map<String, int> _salonSites = <String, int>{
  // D3 delegate — the public salon profile's portfolio rail.
  'lib/features/salon/application/salon_portfolio_notifier.dart': 1,
  // Phase 404 — «Про салон» in salon management (owner + bound admin). Phase
  // 671: the rail moved out of the screen into the promoted `SalonPortfolioRail`
  // (also the salon setup hub's gallery strip); its ONE construction is the
  // `salonPortfolioOwner` helper, which the management screen now calls too.
  'lib/features/salon/presentation/widgets/salon_portfolio_rail.dart': 1,
  // Pull-to-refresh on the public salon profile (`_refreshAll`): ONE
  // `ref.exists(...)`-guarded `ref.refresh(...)` of the shared portfolio
  // entry — the key is spelled twice (exists + refresh). It never creates
  // the entry, so it adds no new portfolio request.
  'lib/features/salon/presentation/public_salon_profile_screen.dart': 2,
};

/// Allowed `PortfolioOwner.masterSelf` construction sites → occurrence count.
/// Phase 621 (MED-10) — every master type has a personal portfolio
/// (`MasterType.hasPersonalPortfolio`: independent, salon master,
/// owner-as-master); an admin has none and never builds this variant. Sites:
///   • the master's own profile (`OwnPortfolioRail`, shared by
///     `MasterProfileScreen` and `SalonMasterProfileScreen`);
///   • the read-only `PublicPortfolioRail` (public master profile AND the
///     «Команда» staff profile; D2 keys the same family entry as the own
///     profile so the surfaces share one cache);
///   • the public screen's pull-to-refresh key.
///
/// This map pins WHICH FILES may construct the variant and how many times; it
/// cannot see the `hasPersonalPortfolio` gate around each construction. That
/// gate is covered behaviourally instead: the owner / admin / salon-master
/// "no portfolio request" screen tests (`owner_own_profile_screen_test.dart`,
/// `admin_own_profile_screen_test.dart`, `salon_master_profile_screen_test.dart`,
/// `public_master_profile_screen_test.dart`,
/// `salon_staff_profile_screen_test.dart`) and
/// `integration_test/portfolio_render_flow_test.dart`.
const Map<String, int> _masterSites = <String, int>{
  // Phase 613 — the ONE own-profile construction (`ownPortfolioOwner`),
  // shared by `MasterProfileScreen` and `SalonMasterProfileScreen` through the
  // promoted `OwnPortfolioRail`.
  'lib/features/master/presentation/widgets/own_portfolio_rail.dart': 1,
  // Phase 621 — the promoted read-only rail: ONE construction, consumed by
  // the public master profile and the salon staff profile (neither builds a
  // `PortfolioOwner` itself).
  'lib/features/master/presentation/widgets/public_portfolio_rail.dart': 1,
  // Phase 760 — the read-only delegate the search card's viewer reads the rest
  // of a master's portfolio through (after a photo tap only).
  'lib/features/master/application/public_master_portfolio_provider.dart': 1,
  // 1 = the pull-to-refresh key in `_refreshAll`, which only `ref.refresh`es
  // the entry when `ref.exists(...)` (i.e. the gated rail already built it).
  'lib/features/master/presentation/public_master_profile_screen.dart': 1,
  // Phase 621 D6/D7 (MAS-48) — the owner-as-master's OWN profile builds its
  // personal portfolio owner (gated on `hasPersonalPortfolio`).
  'lib/features/salon/presentation/owner_own_profile_screen.dart': 1,
  // Phase 663 — the master setup hub (INDEPENDENT_MASTER only, fenced by the
  // `/master/` gate in `auth_redirect.dart`): ONE read-only construction for
  // the «Портфоліо» task count. `master.id` comes from `masterProfileProvider`
  // (`GET /masters/me`), i.e. the signed-in master's OWN id; no write path.
  'lib/features/master/presentation/setup/setup_hub_provider.dart': 1,
};

final RegExp _salonRe = RegExp(
  r'\bPortfolioOwner\s*\.\s*salon\b|\bPortfolioOwnerSalon\s*\(',
);
final RegExp _masterRe = RegExp(
  r'\bPortfolioOwner\s*\.\s*masterSelf\b|\bPortfolioOwnerMasterSelf\s*\(',
);

/// Removes `//` line and `/* */` block comments, leaving string literals
/// intact (a URL's `//` inside quotes is not a comment).
String _stripComments(String src) {
  final StringBuffer out = StringBuffer();
  String? quote;
  for (var i = 0; i < src.length; i++) {
    final String c = src[i];
    final String next = i + 1 < src.length ? src[i + 1] : '';
    if (quote != null) {
      out.write(c);
      if (c == r'\') {
        if (next.isNotEmpty) out.write(next);
        i++;
      } else if (c == quote) {
        quote = null;
      }
      continue;
    }
    if (c == "'" || c == '"') {
      quote = c;
      out.write(c);
      continue;
    }
    if (c == '/' && next == '/') {
      while (i < src.length && src[i] != '\n') {
        i++;
      }
      out.write('\n');
      continue;
    }
    if (c == '/' && next == '*') {
      i += 2;
      while (i + 1 < src.length && !(src[i] == '*' && src[i + 1] == '/')) {
        i++;
      }
      i++;
      continue;
    }
    out.write(c);
  }
  return out.toString();
}

/// Phase 404 audit R4 — portfolio WRITE entry points. A public (client-facing,
/// read-only) screen builds `PortfolioOwner.masterSelf(viewedMasterId)` for a
/// master who is NOT the viewer; a write there would be JWT-resolved to the
/// VIEWER's own portfolio while the cache showed the viewed master's list.
///
/// Phase 405 audit S1 — also the two names that WRAP those writes:
/// `PortfolioEditController` (the controller class) and
/// `PortfolioEditActions` (the editor tap flows). A file that references
/// either holds a write path under a new name; the gate must see it.
final RegExp _portfolioWriteRe = RegExp(
  r'\bportfolioEditControllerProvider\b|\buploadPortfolioPhoto\b|'
  r'\bdeletePortfolioPhoto\b|\bPortfolioEditActions\b|'
  r'\bPortfolioEditController\b',
);

/// Phase 404 audit S2 — ALLOW-list of files in `lib/` that may reference a
/// portfolio WRITE entry point. Any other file — a public screen, a read-only
/// staff/booking/review screen, a `presentation/widgets/` helper, anything —
/// fails the gate. Today only the declaring/internal `lib/core/media/` files.
///
/// Phase 405 (add + delete) adds exactly
///   `lib/features/master/presentation/master_profile_screen.dart` and
///   `lib/features/salon/presentation/salon_management_profile_screen.dart`
/// — owner-context screens where `PortfolioOwner` names the VIEWER's own
/// portfolio (or the salon they manage). Never a client-facing screen.
const Set<String> _portfolioWriteAllowed = <String>{
  // Declares `uploadPortfolioPhoto` / `deletePortfolioPhoto`.
  'lib/core/media/upload/media_upload_repository.dart',
  // Declares `portfolioEditControllerProvider`; calls the two writes.
  'lib/core/media/portfolio/portfolio_edit_controller.dart',
  // Phase 405 — declares `PortfolioEditActions` (the editor flows over a
  // caller-supplied `PortfolioEditController`; reaches no write by itself).
  'lib/core/media/portfolio/portfolio_edit_actions.dart',
  // Phase 405 — the independent master's OWN profile (masterSelf, gated on
  // MasterType.independentMaster).
  'lib/features/master/presentation/master_profile_screen.dart',
  // Phase 613 — the promoted own rail (declares the editor flows' wiring) and
  // the salon master's OWN profile (keeps the write controller alive).
  'lib/features/master/presentation/widgets/own_portfolio_rail.dart',
  'lib/features/master/presentation/salon_master_profile_screen.dart',
  // Phase 664 / 666 (MAS-51) — the setup hub's one «Фото» task (was
  // `portfolio_task_screen.dart`): the independent master's OWN portfolio (id
  // from `masterProfileProvider`; route fenced to INDEPENDENT_MASTER by the
  // `/master/` gate); reuses the shared editor flows.
  'lib/features/master/presentation/setup/photos_task_screen.dart',
  // Phase 405 — salon management «Про салон» (owner of this salon / its
  // admin, D3): it keeps the write controller alive (`ref.listen`).
  'lib/features/salon/presentation/salon_management_profile_screen.dart',
  // Phase 671 — the rail promoted out of that screen (declares the editor
  // flows' wiring; also the salon setup hub's gallery strip).
  'lib/features/salon/presentation/widgets/salon_portfolio_rail.dart',
  // Phase 621 D6/D7 (MAS-48) — the owner-as-master's OWN profile writes to
  // its personal master portfolio.
  'lib/features/salon/presentation/owner_own_profile_screen.dart',
  // M623 (CLI-115/116) — the client-note card: the note EDITOR owns its (max
  // 2) photos and reuses the rail's `PortfolioAddTile` as the add slot. It
  // writes only the author's own private note photos, never a portfolio.
  'lib/features/client_notes/presentation/widgets/note_detail_card.dart',
};

/// Phase 405 — the rail's EDITOR affordances. A read-only / public screen
/// that passed `onAdd` / `onDelete` (or the pending-upload hooks) to
/// `PortfolioRail` would offer a write button that is JWT-resolved to the
/// VIEWER's portfolio. Only [_portfolioWriteAllowed] screens may pass them;
/// the declaring file (which forwards them in `fromAsync`) is exempt.
const String _railDeclaringFile = 'lib/shared/widgets/portfolio_rail.dart';

/// A construction of the rail or of one of its editor tiles.
final RegExp _railCallRe = RegExp(
  r'\b(?:PortfolioRail(?:\s*\.\s*fromAsync)?|PortfolioTile|PortfolioAddTile)'
  r'\s*\(',
);

/// An editor argument inside such a construction.
final RegExp _railEditorArgRe = RegExp(
  r'\b(?:onAdd|onDelete|pending|onRetryPending|onDiscardPending|showCount|'
  r'onRemove|previewFile)\s*:',
);

/// The argument text of the call whose `(` is at [open] — up to its matching
/// `)` (string literals with parentheses are rare enough here to ignore).
String _callArgs(String src, int open) {
  var depth = 0;
  for (var i = open; i < src.length; i++) {
    if (src[i] == '(') depth++;
    if (src[i] == ')' && --depth == 0) return src.substring(open, i + 1);
  }
  return src.substring(open);
}

/// Whether [src] (comment-stripped) builds the rail / a rail tile with an
/// editor affordance. `PortfolioAddTile(...)` is an editor affordance by
/// itself.
bool _passesRailEditorArgs(String src) {
  for (final RegExpMatch m in _railCallRe.allMatches(src)) {
    final String call = m.group(0) ?? '';
    if (call.startsWith('PortfolioAddTile')) return true;
    if (_railEditorArgRe.hasMatch(_callArgs(src, m.end - 1))) return true;
  }
  return false;
}

/// Every hand-written `.dart` file under `lib/` (generated code excluded).
Iterable<String> _libSources() sync* {
  for (final FileSystemEntity e in Directory('lib').listSync(recursive: true)) {
    if (e is! File) continue;
    final String path = e.path.replaceAll(r'\', '/');
    if (!path.endsWith('.dart') ||
        path.endsWith('.g.dart') ||
        path.endsWith('.freezed.dart')) {
      continue;
    }
    yield path;
  }
}

Map<String, int> _sites(RegExp re) {
  final Map<String, int> found = <String, int>{};
  for (final FileSystemEntity e in Directory('lib').listSync(recursive: true)) {
    if (e is! File) continue;
    final String path = e.path.replaceAll(r'\', '/');
    if (!path.endsWith('.dart') ||
        path.endsWith('.g.dart') ||
        path.endsWith('.freezed.dart') ||
        path == _declaringFile) {
      continue;
    }
    final int n = re.allMatches(_stripComments(e.readAsStringSync())).length;
    if (n > 0) found[path] = n;
  }
  return found;
}

void main() {
  test('the matchers catch every construction spelling and ignore '
      'comments / patterns (self-check, so the gate cannot pass '
      'vacuously)', () {
    for (final String s in <String>[
      "PortfolioOwner.salon('a')",
      "const PortfolioOwner.salon('a')",
      'PortfolioOwner.salon',
      "PortfolioOwnerSalon('a')",
    ]) {
      expect(_salonRe.hasMatch(_stripComments(s)), isTrue, reason: s);
      expect(_masterRe.hasMatch(_stripComments(s)), isFalse, reason: s);
    }
    for (final String s in <String>[
      "PortfolioOwner.masterSelf('m')",
      'PortfolioOwner.masterSelf',
      "PortfolioOwnerMasterSelf('m')",
    ]) {
      expect(_masterRe.hasMatch(_stripComments(s)), isTrue, reason: s);
    }
    for (final String s in <String>[
      "// PortfolioOwner.salon('a')",
      "/* PortfolioOwner.masterSelf('m') */",
      'final PortfolioOwnerSalon o => o.salonId,',
      "'https://x' // PortfolioOwner.salon('a')",
    ]) {
      final String code = _stripComments(s);
      expect(
        _salonRe.hasMatch(code) || _masterRe.hasMatch(code),
        isFalse,
        reason: s,
      );
    }
  });

  test(
    'PortfolioOwner.salon is built ONLY on salon screens (allow-listed)',
    () {
      final Map<String, int> found = _sites(_salonRe);
      expect(
        found,
        _salonSites,
        reason:
            'A new salon-portfolio site must be a SALON screen and be '
            'added to _salonSites deliberately (D9).',
      );
      for (final String path in found.keys) {
        expect(path, startsWith('lib/features/salon/'));
      }
    },
  );

  test('PortfolioOwner.masterSelf is built ONLY at allow-listed '
      'own-master-portfolio sites — never on a salon-management screen', () {
    final Map<String, int> found = _sites(_masterRe);
    expect(
      found,
      _masterSites,
      reason:
          'A new master-portfolio site must be a master-portfolio screen '
          'and be added to _masterSites deliberately (D9, MED-10).',
    );
    for (final String path in found.keys) {
      expect(
        path,
        anyOf(
          startsWith('lib/features/master/'),
          // MAS-48: the owner-as-master's own profile.
          'lib/features/salon/presentation/owner_own_profile_screen.dart',
        ),
      );
    }
  });

  group('portfolio WRITE entry points are referenced ONLY by allow-listed '
      'files (R4 / S2)', () {
    test('positive control: the write matcher fires on real source and on '
        'every spelling, and ignores comments', () {
      // Real file on disk — proves the reader + matcher see production code.
      const String writer =
          'lib/core/media/portfolio/portfolio_edit_controller.dart';
      expect(
        _portfolioWriteRe.hasMatch(
          _stripComments(File(writer).readAsStringSync()),
        ),
        isTrue,
        reason: '$writer calls the repository write methods',
      );
      // S1 — the wrapper file is seen too (real source, not a sample).
      const String wrapper =
          'lib/core/media/portfolio/portfolio_edit_actions.dart';
      expect(
        _portfolioWriteRe.hasMatch(
          _stripComments(File(wrapper).readAsStringSync()),
        ),
        isTrue,
        reason: '$wrapper wraps the controller',
      );
      for (final String s in <String>[
        'ref.read(portfolioEditControllerProvider(owner).notifier)',
        'repo.uploadPortfolioPhoto(owner, file)',
        'repo.deletePortfolioPhoto(owner, id)',
        // S1 — the wrappers, under their own names.
        'final PortfolioEditActions a = PortfolioEditActions(host: this)',
        'PortfolioEditController Function() readController',
        'ref.read(someAlias.notifier) as PortfolioEditController',
      ]) {
        expect(
          _portfolioWriteRe.hasMatch(_stripComments(s)),
          isTrue,
          reason: s,
        );
      }
      for (final String s in <String>[
        '// portfolioEditControllerProvider',
        '/* PortfolioEditActions */',
        '// [PortfolioEditController]',
        // Word-bounded: a longer identifier is not the wrapper.
        'MyPortfolioEditActionsX()',
      ]) {
        expect(
          _portfolioWriteRe.hasMatch(_stripComments(s)),
          isFalse,
          reason: s,
        );
      }
    });

    test('the scanned set is not vacuously empty — it covers the public '
        'and other read-only screens and presentation/widgets/', () {
      final List<String> scanned = _libSources().toList();
      expect(
        scanned,
        containsAll(<String>[
          'lib/features/master/presentation/public_master_profile_screen.dart',
          'lib/features/salon/presentation/public_salon_profile_screen.dart',
          // Phase 407 — the read-only full-screen viewer (opened from editor
          // AND public rails) is scanned: it must never reach a write.
          'lib/shared/widgets/portfolio_photo_viewer.dart',
          ..._portfolioWriteAllowed,
        ]),
      );
      expect(
        scanned.where((String p) => p.contains('/presentation/widgets/')),
        isNotEmpty,
      );
    });

    test('no file outside _portfolioWriteAllowed references '
        'portfolioEditControllerProvider, uploadPortfolioPhoto or '
        'deletePortfolioPhoto', () {
      final Set<String> found = <String>{
        for (final String path in _libSources())
          if (_portfolioWriteRe.hasMatch(
            _stripComments(File(path).readAsStringSync()),
          ))
            path,
      };
      expect(found, isNotEmpty, reason: 'gate would pass vacuously');
      expect(
        found.difference(_portfolioWriteAllowed),
        isEmpty,
        reason:
            'Only owner-context screens may write a portfolio (phase 405 '
            'adds them here deliberately). On a public / read-only screen '
            'PortfolioOwner.masterSelf names the VIEWED master, while the '
            'write would be JWT-resolved to the VIEWER\'s own portfolio.',
      );
    });
  });

  group('PortfolioRail editor affordances (onAdd / onDelete / pending) are '
      'passed ONLY by write-allowed screens (phase 405)', () {
    test('self-check: the extractor fires on every editor spelling and '
        'ignores read-only constructions and comments', () {
      for (final String s in <String>[
        'PortfolioRail(onAdd: _add)',
        'PortfolioRail.fromAsync(async, onDelete: (p) {})',
        'PortfolioRail.fromAsync(a, railKey: k, onRetry: () => f(x), '
            'pending: p)',
        'PortfolioRail(photos: x, showCount: true)',
        'PortfolioTile(index: 0, onRemove: () {})',
        'PortfolioAddTile(onTap: () {})',
      ]) {
        expect(_passesRailEditorArgs(_stripComments(s)), isTrue, reason: s);
      }
      for (final String s in <String>[
        'PortfolioRail(photos: x, hideWhenEmpty: true)',
        'PortfolioRail.fromAsync(a, onRetry: () => go(onAdd))',
        "PortfolioRail.fromAsync(a, railKey: const Key('x'))",
        '// PortfolioRail(onAdd: _add)',
        'PortfolioRail(photos: x); Foo(onAdd: y)',
        // Phase 407 — the viewer tap is a READ affordance, not an editor arg.
        'PortfolioRail(photos: x, onPhotoTap: (i) => open(x, i))',
        'PortfolioRail.fromAsync(a, hideWhenEmpty: true, onPhotoTap: f)',
        'PortfolioTile(index: 0, onTap: () {})',
      ]) {
        expect(_passesRailEditorArgs(_stripComments(s)), isFalse, reason: s);
      }
    });

    test('the public / read-only rail call sites are scanned (not vacuous) '
        'and pass NO editor argument', () {
      // The promoted read-only master rail (phase 621: public master profile
      // AND the staff profile consume it) builds the shared rail — proves
      // the scan sees a real read-only call site.
      const String publicMaster =
          'lib/features/master/presentation/widgets/public_portfolio_rail.dart';
      expect(
        _railCallRe.hasMatch(
          _stripComments(File(publicMaster).readAsStringSync()),
        ),
        isTrue,
        reason: '$publicMaster builds a rail',
      );
      // Phase 406 — the public salon profile builds the shared rail too (its
      // private rail is gone), so the check below now really
      // scans a rail construction there instead of passing vacuously.
      const String publicSalon =
          'lib/features/salon/presentation/public_salon_profile_screen.dart';
      expect(
        _railCallRe.hasMatch(
          _stripComments(File(publicSalon).readAsStringSync()),
        ),
        isTrue,
        reason: '$publicSalon builds a rail',
      );
      // Every read-only / public screen near the portfolio must pass no
      // editor argument.
      for (final String path in <String>[
        publicMaster,
        publicSalon,
        'lib/features/master/presentation/public_master_profile_screen.dart',
        'lib/features/salon/presentation/salon_staff_profile_screen.dart',
      ]) {
        expect(
          _passesRailEditorArgs(_stripComments(File(path).readAsStringSync())),
          isFalse,
          reason: path,
        );
      }
    });

    test('every file passing an editor argument is an allow-listed '
        'owner-context screen — and both of them do', () {
      final Set<String> found = <String>{
        for (final String path in _libSources())
          if (path != _railDeclaringFile &&
              _passesRailEditorArgs(
                _stripComments(File(path).readAsStringSync()),
              ))
            path,
      };
      expect(found, <String>{
        'lib/features/master/presentation/widgets/own_portfolio_rail.dart',
        // Phase 671: promoted out of the management profile screen.
        'lib/features/salon/presentation/widgets/salon_portfolio_rail.dart',
        // M623: the note editor's add slot (`PortfolioAddTile`) + remove badge.
        'lib/features/client_notes/presentation/widgets/note_detail_card.dart',
        // Phase 664 / 666: the setup hub's «Фото» task grid (add tile +
        // badges).
        'lib/features/master/presentation/setup/photos_task_screen.dart',
      });
      expect(found.difference(_portfolioWriteAllowed), isEmpty);
    });
  });

  test('the allow-lists themselves respect the context split', () {
    for (final String path in _salonSites.keys) {
      expect(path, startsWith('lib/features/salon/'));
    }
    for (final String path in _masterSites.keys) {
      expect(
        path,
        anyOf(
          startsWith('lib/features/master/'),
          // MAS-48: the owner-as-master's own profile.
          'lib/features/salon/presentation/owner_own_profile_screen.dart',
        ),
      );
    }
  });
}
