import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dream/features/agents/data/agent_fixtures.dart';
import 'package:dream/features/agents/models/agent_models.dart';
import 'package:dream/features/agents/presentation/pages/agent_page.dart';
import 'package:dream/features/agents/presentation/pages/agents_tab_page.dart';
import 'package:dream/features/agents/presentation/widgets/agent_avatar.dart';
import 'package:dream/features/agents/presentation/widgets/agent_orb.dart';
import 'package:dream/features/agents/presentation/widgets/agent_sparkline.dart';
import 'package:dream/features/agents/presentation/widgets/hire_agent_sheet.dart';
import 'package:dream/features/agents/services/agents_service.dart';

import 'agents_harness.dart';

/// One agent whose feed holds every event type.
class ScriptedSource extends FailingAgentsSource {
  ScriptedSource() : super(AgentErrorCode.unknown);

  final agent = Agent.fromJson({
    'id': 'ag_all',
    'kind': 'scout',
    'name': 'Scout',
    'mode': 'live',
    'status': 'running',
    'risk': 2,
    'budgetUsd': 100,
    'runFor': 'open',
    'confirmTrades': true,
    'stats': {'pnlUsd': 1.5, 'pnlTodayUsd': 0.4, 'trades': 2, 'wins': 1},
    'positions': [
      {
        'symbol': 'WIF',
        'side': 'long',
        'sizeUsd': 30,
        'leverage': 2,
        'entryPrice': 2.41,
        'stopPrice': 2.29,
        'takeProfitPrice': 2.65,
        'pnlUsd': -0.3,
      },
    ],
  })!;

  static Map<String, dynamic> _e(
    String id,
    String type,
    String text,
    int minutesAgo, [
    Map<String, dynamic>? data,
  ]) => {
    'id': id,
    'agentId': 'ag_all',
    'createdAt': kAgentsTestNow
        .subtract(Duration(minutes: minutesAgo))
        .toIso8601String(),
    'type': type,
    'text': text,
    'data': data,
  };

  late final events = AgentEvent.listFromJson({
    'events': [
      _e('e14', 'proposal', 'Go long BONK?', 1, {
        'symbol': 'BONK',
        'side': 'long',
        'sizeUsd': 20,
        'leverage': 2,
        'proposalStatus': 'pending',
        'expiresAt': kAgentsTestNow
            .add(const Duration(minutes: 9))
            .toIso8601String(),
      }),
      _e('e13', 'proposal', 'Go short JUP?', 20, {
        'symbol': 'JUP',
        'side': 'short',
        'proposalStatus': 'declined',
      }),
      _e('e12', 'proposal_expired', 'No answer, so I skipped it.', 30),
      _e('e11', 'error', 'The order did not go through.', 40),
      _e('e10', 'daily_summary', 'Yesterday: 2 trades.', 50, {'pnlUsd': 1.1}),
      _e('e9', 'resumed', 'Back on.', 60),
      _e('e8', 'paused', 'Paused by you.', 70),
      _e('e7', 'skipped', 'Nothing heating up.', 80),
      _e('e6', 'closed', 'Closed WIF.', 90, {
        'symbol': 'WIF',
        'pnlUsd': 1.2,
        'reason': 'take_profit',
      }),
      _e('e5', 'opened', 'Bought WIF.', 100, {
        'symbol': 'WIF',
        'side': 'long',
        'sizeUsd': 30,
        'leverage': 2,
      }),
      _e('e4', 'something_new', 'A newer kind of note.', 110),
      _e('e3', 'stopped', 'Stopped once before.', 120),
      _e('e2', 'ended', 'An earlier run ended.', 130),
      _e('e1', 'started', 'I\'m on.', 140),
    ],
  });

  @override
  bool get isSample => true;
  @override
  Future<List<RosterAgent>> fetchRoster() async => const [];
  @override
  Future<List<Agent>> fetchAgents() async => [agent];
  @override
  Future<List<AgentEvent>> fetchEvents(
    String agentId, {
    DateTime? before,
    int limit = 50,
  }) async => before == null ? events : const [];
}

/// The roster says Rider may go live; the server disagrees (its record
/// changed since the roster loaded).
class PracticeOnlyServer extends SampleAgentsSource {
  PracticeOnlyServer() : super(latency: Duration.zero, now: kAgentsTestNow);

  @override
  Future<Agent> hire(HireRequest request) async {
    if (request.mode == AgentMode.live) {
      throw const AgentsApiException(
        AgentErrorCode.practiceOnly,
        'Practice only until its record is positive after fees.',
        status: 409,
      );
    }
    return super.hire(request);
  }
}

Finder _text(String s) => find.text(s, skipOffstage: false);

/// Roster cards, found by their taglines (agent names also label the orbs).
final _riderCard = _text('Rides strong trends on the big coins');
final _scoutCard = _text('Catches coins that are heating up');
final _carryCard = _text('Gets paid funding when the crowd leans too far');

const _blockedReason = 'Practice only until its record is positive after fees.';

/// The Practice switch in the hire sheet.
Switch _practiceSwitch(WidgetTester tester) => tester.widget<Switch>(
  find.descendant(
    of: find
        .ancestor(
          of: find.text('Practice with fake money'),
          matching: find.byType(Row),
        )
        .first,
    matching: find.byType(Switch),
  ),
);

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await settle(tester);
}

void main() {
  group('Agents home', () {
    testWidgets('shows your agents, the roster and the sample marker', (
      tester,
    ) async {
      await pumpAgents(
        tester,
        const AgentsTabPage(),
        overrides: overridesFor(following: [followedLeader()]),
      );

      expect(find.text('Agents'), findsOneWidget);
      expect(find.text('3'), findsOneWidget); // credits
      expect(find.text('YOUR AGENTS'), findsOneWidget);
      expect(find.text('SAMPLE DATA'), findsOneWidget);
      // Orb tiles: running first, then Shadow, then the rest.
      expect(find.text('Practice'), findsNWidgets(2)); // Rider and Scout
      expect(find.text('+\$4.20 today'), findsOneWidget);
      expect(find.text('daily limit'), findsOneWidget);
      expect(find.text('Copying'), findsOneWidget);
      expect(find.text('Mango Mike'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(r'^Rider, practice agent\.')),
        findsOneWidget,
      );
      // Roster, with where each record comes from. Snap left the roster.
      expect(_text('HIRE AN AGENT'), findsOneWidget);
      expect(_text('Scout'), findsNWidgets(2)); // orb and roster card
      expect(_text('Shadow'), findsNWidgets(2));
      expect(_text('Snap'), findsNothing);
      expect(_text('+1,609.5% · 8.8 years · simulated'), findsOneWidget);
      expect(_text('Pick from ranked traders'), findsOneWidget);
      expect(_text('New · no record yet'), findsOneWidget);
    });

    testWidgets('agents show their portraits, with no text shadows', (
      tester,
    ) async {
      await pumpAgents(
        tester,
        const AgentsTabPage(),
        overrides: overridesFor(following: [followedLeader()]),
        tall: 3,
      );
      // No text shadows: Impeller drew the old orb glyph's away from it.
      for (final p in tester.renderObjectList<RenderParagraph>(
        find.byType(RichText),
      )) {
        p.text.visitChildren((span) {
          expect(span.style?.shadows, isNull, reason: span.toPlainText());
          return true;
        });
        expect(p.text.style?.shadows, isNull);
      }
      expect(find.byType(Hero), findsNothing);

      // Every agent with a portrait shows it, never the orb.
      final avatars = tester.widgetList<AgentAvatar>(find.byType(AgentAvatar));
      expect(avatars.where((a) => a.kind == AgentKind.copy).length, 2);
      // Your 3 agents and Shadow; the roster's Rider, Scout, Carry, Shadow.
      expect(avatars.length, 8);
      expect(find.byType(AgentOrb), findsNothing);
      for (final a in avatars) {
        final asset = AgentAvatar.assetFor(a.kind)!;
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Image &&
                w.image is AssetImage &&
                (w.image as AssetImage).assetName == asset,
          ),
          findsWidgets,
        );
      }
    });

    testWidgets('a kind without a portrait falls back to the orb', (
      tester,
    ) async {
      await pumpAgents(
        tester,
        Center(child: AgentAvatar(kind: AgentKind.unknown, size: 96)),
      );
      expect(find.byType(AgentOrb), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      // The glyph and its blurred shadow, both centred on the orb.
      final glyphs = find.byWidgetPredicate(
        (w) => w is Icon && w.icon == agentGlyph(AgentKind.unknown),
      );
      expect(glyphs, findsNWidgets(2));
      final orb = tester.getRect(find.byType(AgentOrb));
      for (final g in glyphs.evaluate()) {
        final center = tester
            .getRect(find.byElementPredicate((e) => e == g))
            .center;
        expect((center - orb.center).distance, lessThan(orb.width * 0.05));
      }
      expect(AgentAvatar.assetFor(AgentKind.reversion), isNull);
      expect(AgentAvatar.assets, hasLength(4));
    });

    testWidgets('practice-only agents carry a tag in words', (tester) async {
      await pumpAgents(tester, const AgentsTabPage());
      // Scout and Carry; not Rider, not Shadow.
      expect(_text('PRACTICE ONLY'), findsNWidgets(2));
      expect(
        find.bySemanticsLabel(RegExp(r'^Scout\. .*\. Practice only$')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'^Carry\. .*\. Practice only$')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'^Rider\. .*Practice only$')),
        findsNothing,
      );
    });

    testWidgets('with no agents it says so in one line', (tester) async {
      await pumpAgents(
        tester,
        const AgentsTabPage(),
        overrides: overridesFor(source: sampleAgents(seeded: false)),
      );
      expect(
        find.text('No agents yet. Hire one below to trade while you\'re away.'),
        findsOneWidget,
      );
      expect(_text('Rider'), findsOneWidget); // only the roster card
    });

    testWidgets('offline: says what failed and still offers Shadow', (
      tester,
    ) async {
      await pumpAgents(
        tester,
        const AgentsTabPage(),
        overrides: overridesFor(
          backend: AgentsBackend(
            server: FailingAgentsSource(AgentErrorCode.network),
            sample: sampleAgents(),
          ),
        ),
      );
      expect(find.text('Couldn\'t load your agents.'), findsOneWidget);
      expect(
        find.text('Couldn\'t load the agents you can hire.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsNWidgets(2));
      expect(_text('Shadow'), findsOneWidget);
      expect(find.text('SAMPLE DATA'), findsNothing);
    });

    testWidgets('a Shadow orb opens that copy, and its card opens Shadow', (
      tester,
    ) async {
      await pumpAgents(
        tester,
        const AgentsTabPage(),
        overrides: overridesFor(following: [followedLeader()]),
      );
      await tester.tap(find.text('Copying'));
      await settle(tester);
      expect(find.text('Copies this trader\'s new trades'), findsOneWidget);
      expect(find.text('Unfollow'), findsOneWidget);
      expect(find.text('Find more traders'), findsOneWidget);

      await tester.tap(find.text('Find more traders'));
      await settle(tester);
      expect(find.text('Copies a trader you pick'), findsOneWidget);
      expect(_text('CHECK ANY WALLET'), findsOneWidget);
    });

    testWidgets('tapping an agent opens its page', (tester) async {
      await pumpAgents(tester, const AgentsTabPage());
      await tester.tap(find.text('Practice').last); // Scout's orb
      await settle(tester);
      expect(find.byType(AgentPage), findsOneWidget);
      expect(find.text('Ends in 5 days'), findsOneWidget);
    });
  });

  group('Hire sheet', () {
    testWidgets('step one explains, step two sets limits and starts', (
      tester,
    ) async {
      await pumpAgents(tester, const AgentsTabPage());
      await _tapVisible(tester, _riderCard);

      // Data first: the face, the record as a number and a curve, chips.
      final sheet = find.byType(HireAgentSheet);
      expect(
        find.descendant(of: sheet, matching: find.byType(AgentAvatar)),
        findsOneWidget,
      );
      expect(find.text('+1,609.5%'), findsOneWidget);
      expect(find.text('8.8 years · simulated'), findsOneWidget);
      expect(find.byType(AgentSparkline), findsOneWidget);
      expect(find.text('Worst dip -33.8%'), findsOneWidget);
      expect(find.text('611 trades'), findsOneWidget);
      // The record's source note sits under "How it decides", folded.
      const riderNote =
          'Backtest on BTC, ETH and SOL, Feb 2018 to Dec 2026, net of fees.';
      expect(_text(riderNote), findsNothing);
      await _tapVisible(tester, _text('How it decides'));
      expect(_text(riderNote), findsOneWidget);
      await _tapVisible(tester, _text('How it decides'));
      for (final trait in [
        'Checks once a day',
        'Long or short',
        'Stop on every trade',
      ]) {
        expect(_text(trait), findsOneWidget);
      }
      expect(
        _text('Agents can lose money. Markets are risky.'),
        findsOneWidget,
      );

      await _tapVisible(tester, _text('Get started'));
      expect(find.text('Set its limits'), findsOneWidget);
      expect(find.text('BUDGET'), findsOneWidget);
      expect(find.text('Risk'), findsOneWidget);
      expect(find.text('Up to 2× leverage'), findsOneWidget);
      expect(find.text('About \$7.50 a trade'), findsOneWidget);
      expect(find.text('Stops for the day after -\$4.00'), findsOneWidget);

      // Not the first agent: live by default, with the credit note.
      expect(_text('Start agent'), findsOneWidget);
      expect(
        _text('Each live trade uses 1 credit. You have 3.'),
        findsOneWidget,
      );

      // Higher risk, bigger budget: the implied numbers follow.
      await tester.tap(find.text('\$100'));
      await tester.pumpAndSettle();
      expect(find.text('About \$15.00 a trade'), findsOneWidget);

      await _tapVisible(tester, _text('Practice with fake money'));
      expect(_text('Start practice'), findsOneWidget);
      await _tapVisible(tester, _text('Start practice'));

      expect(find.byType(AgentPage), findsOneWidget);
      expect(find.text('Rider'), findsOneWidget);
      expect(find.text('PRACTICE'), findsOneWidget);
      expect(find.text('Ends in 3 days'), findsOneWidget);
      expect(
        find.textContaining(
          'I\'m on with \$100 of practice money at low risk, for 3 days.',
          skipOffstage: false,
        ),
        findsOneWidget,
      );
    });

    testWidgets('a first agent starts in practice', (tester) async {
      await pumpAgents(
        tester,
        const AgentsTabPage(),
        overrides: overridesFor(source: sampleAgents(seeded: false)),
      );
      await _tapVisible(tester, _text('Rider'));
      await _tapVisible(tester, _text('Get started'));
      expect(_text('Start practice'), findsOneWidget);
    });

    testWidgets('a budget under \$10 cannot start', (tester) async {
      await pumpAgents(tester, const AgentsTabPage());
      await _tapVisible(tester, _riderCard);
      await _tapVisible(tester, _text('Get started'));
      await tester.enterText(find.byType(TextField), '5');
      await tester.pumpAndSettle();
      expect(find.text('Minimum \$10.'), findsOneWidget);
      await _tapVisible(tester, _text('Start agent'));
      expect(find.text('Set its limits'), findsOneWidget); // still open
    });

    testWidgets('live with no credits points to credits first', (tester) async {
      await pumpAgents(
        tester,
        const AgentsTabPage(),
        overrides: overridesFor(credits: 0),
      );
      await _tapVisible(tester, _riderCard);
      await _tapVisible(tester, _text('Get started'));
      expect(
        _text('Each live trade uses 1 credit. You have none.'),
        findsOneWidget,
      );
      await _tapVisible(tester, _text('Start agent'));
      expect(
        _text('Live trades use credits. You have none left.'),
        findsOneWidget,
      );
      expect(_text('Get credits'), findsNWidgets(2));
      expect(find.byType(AgentPage), findsNothing);
    });

    testWidgets('a wallet from outside Dream can only practice', (
      tester,
    ) async {
      await pumpAgents(
        tester,
        const AgentsTabPage(),
        overrides: overridesFor(externalWallet: true),
      );
      await _tapVisible(tester, _riderCard);
      await _tapVisible(tester, _text('Get started'));
      expect(
        _text(
          'Live agents need a Dream wallet. Practice works with any wallet.',
        ),
        findsOneWidget,
      );
      expect(_text('Start practice'), findsOneWidget);
    });

    testWidgets('too many agents says to stop one', (tester) async {
      final sample = sampleAgents();
      const extra = HireRequest(
        kind: AgentKind.trend,
        mode: AgentMode.practice,
        budgetUsd: 20,
        risk: 1,
        runFor: AgentRunFor.oneDay,
        confirmTrades: false,
      );
      await sample.hire(extra);
      await sample.hire(extra);
      await pumpAgents(
        tester,
        const AgentsTabPage(),
        overrides: overridesFor(source: sample),
      );
      await _tapVisible(tester, _riderCard);
      await _tapVisible(tester, _text('Get started'));
      await _tapVisible(tester, _text('Start agent'));
      expect(
        _text('You can run 5 agents at once. Stop one to start another.'),
        findsOneWidget,
      );
      expect(_text('Your agents'), findsOneWidget);
    });

    testWidgets('a practice-only agent locks practice on and says why', (
      tester,
    ) async {
      // Not the first agent and credits to spare: live would be the default.
      await pumpAgents(tester, const AgentsTabPage());
      await _tapVisible(tester, _scoutCard);
      await _tapVisible(tester, _text('How it decides'));
      expect(
        _text(
          'Dream\'s house practice account, \$1,000 at medium risk, over the last 12 days, net of fees.',
        ),
        findsOneWidget,
      );
      await _tapVisible(tester, _text('Get started'));

      expect(_text(_blockedReason), findsOneWidget);
      expect(_practiceSwitch(tester).value, isTrue);
      expect(_practiceSwitch(tester).onChanged, isNull);
      expect(_text('Start practice'), findsOneWidget);
      expect(
        find.textContaining('Each live trade uses 1 credit'),
        findsNothing,
      );

      // Tapping the row cannot turn practice off.
      await _tapVisible(tester, _text('Practice with fake money'));
      expect(_text('Start practice'), findsOneWidget);
      expect(_text('Start agent'), findsNothing);

      await _tapVisible(tester, _text('Start practice'));
      expect(find.byType(AgentPage), findsOneWidget);
      expect(find.text('PRACTICE'), findsOneWidget);
    });

    testWidgets('a practice_only answer locks practice on the same way', (
      tester,
    ) async {
      await pumpAgents(
        tester,
        const AgentsTabPage(),
        overrides: overridesFor(source: PracticeOnlyServer()),
      );
      await _tapVisible(tester, _riderCard);
      await _tapVisible(tester, _text('Get started'));
      expect(_text(_blockedReason), findsNothing);
      expect(_practiceSwitch(tester).onChanged, isNotNull);

      await _tapVisible(tester, _text('Start agent'));
      expect(find.byType(AgentPage), findsNothing);
      expect(_text(_blockedReason), findsOneWidget);
      expect(_practiceSwitch(tester).value, isTrue);
      expect(_practiceSwitch(tester).onChanged, isNull);
      expect(_text('Start practice'), findsOneWidget);
      // The reason is the whole message: no warning on top.
      expect(find.textContaining('Something went wrong'), findsNothing);

      await _tapVisible(tester, _text('Start practice'));
      expect(find.byType(AgentPage), findsOneWidget);
    });

    testWidgets('no record yet is one line from the server\'s note', (
      tester,
    ) async {
      await pumpAgents(tester, const AgentsTabPage());
      await _tapVisible(tester, _carryCard);
      expect(_text('New · practice record builds from today'), findsOneWidget);
      expect(find.byType(AgentSparkline), findsNothing);
      expect(_text('Earns funding'), findsOneWidget);
    });

    testWidgets('step one has no promise rows; its rules start folded', (
      tester,
    ) async {
      await pumpAgents(tester, const AgentsTabPage());
      await _tapVisible(tester, _riderCard);
      for (final promise in [
        'Runs while you\'re away',
        'Every trade has a stop',
        'You stay in control',
      ]) {
        expect(_text(promise), findsNothing);
      }
      expect(_text('TRACK RECORD'), findsNothing);
      expect(_text('How it decides'), findsOneWidget);
      expect(_text('Holds until that changes.'), findsNothing);
      expect(_text('MARKETS'), findsNothing);

      await _tapVisible(tester, _text('How it decides'));
      expect(_text('Holds until that changes.'), findsOneWidget);
      expect(_text('MARKETS'), findsOneWidget);
      expect(_text('Days to weeks'), findsOneWidget);

      await _tapVisible(tester, _text('How it decides'));
      expect(_text('Holds until that changes.'), findsNothing);
    });

    for (final dpr in [2.625, 3.0]) {
      testWidgets('step one fits a 1200×2670 phone at ${dpr}x', (tester) async {
        await pumpAgents(
          tester,
          const AgentsTabPage(),
          physicalSize: const Size(1200, 2670),
          pixelRatio: dpr,
          // Status bar and gesture bar.
          padding: FakeViewPadding(top: 32 * dpr, bottom: 24 * dpr),
        );
        await _tapVisible(tester, _riderCard);
        final scroll = find
            .descendant(
              of: find.byType(HireAgentSheet),
              matching: find.byType(Scrollable),
            )
            .first;
        final position = tester.state<ScrollableState>(scroll).position;
        expect(position.maxScrollExtent, 0);
        // Everything down to the risk line sits above the gesture bar.
        final screenBottom = 2670 / dpr - 24;
        expect(
          tester
              .getRect(_text('Agents can lose money. Markets are risky.'))
              .bottom,
          lessThanOrEqualTo(screenBottom),
        );
        expect(
          tester.getRect(_text('Get started')).bottom,
          lessThanOrEqualTo(screenBottom),
        );
      });
    }
  });

  group('Agent page', () {
    testWidgets('draws every event type as a message or a line', (
      tester,
    ) async {
      await pumpAgents(
        tester,
        const AgentPage(agentId: 'ag_all'),
        overrides: overridesFor(source: ScriptedSource()),
        tall: 4,
      );

      // Header, status and stats.
      expect(find.text('Scout'), findsWidgets);
      expect(find.text('LIVE'), findsOneWidget);
      expect(find.text('Runs until you stop it'), findsOneWidget);
      expect(find.text('Running'), findsOneWidget);
      expect(find.text('+\$1.50'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(
        find.text('\$100.00 budget · Low risk · asks first'),
        findsOneWidget,
      );

      // Open trade with stop and target.
      expect(find.text('WIF'), findsOneWidget);
      expect(find.text('LONG 2×'), findsOneWidget);
      expect(find.text('\$2.2900'), findsOneWidget);
      expect(find.text('\$2.6500'), findsOneWidget);

      // Messages and quiet lines, newest first.
      for (final f in [
        find.text('Go long BONK?'),
        find.text('Proposed · BONK Long · \$20.00 · 2×'),
        find.text('Expires in 9 min'),
        find.text('Approve'),
        find.text('Decline'),
        find.text('Declined'),
        find.text('No answer, so I skipped it.'),
        find.text('Problem'),
        find.text('The order did not go through.'),
        find.text('Day summary'),
        find.text('+\$1.10 today'),
        find.textContaining('Back on.'),
        find.textContaining('Paused by you.'),
        find.text('Nothing heating up.'),
        find.text('Closed · +\$1.20'),
        find.text('Target hit'),
        find.text('Opened · WIF Long · \$30.00 · 2×'),
        find.text('A newer kind of note.'),
        find.textContaining('Stopped once before.'),
        find.textContaining('An earlier run ended.'),
        find.textContaining('I\'m on.'),
      ]) {
        expect(f, findsOneWidget);
      }
      // Actions.
      expect(find.text('Pause'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Stop'), findsOneWidget);
    });

    testWidgets('approving a proposal opens the trade', (tester) async {
      await pumpAgents(tester, const AgentPage(agentId: 'sample-scout'));
      expect(find.text('Expires in 8 min'), findsOneWidget);
      await tester.tap(find.text('Approve'));
      await settle(tester);
      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      expect(find.text('Opened · SUI Long · \$15.00 · 2×'), findsOneWidget);
    });

    testWidgets('a long started line wraps evenly, time on the last line', (
      tester,
    ) async {
      await pumpAgents(
        tester,
        const AgentPage(agentId: 'sample-rider'),
        tall: 4,
      );
      final line = find.textContaining('I\'m on with \$200 of practice money');
      expect(line, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(line);
      final plain = paragraph.text.toPlainText();
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: plain.length),
      );
      // Line widths, top to bottom.
      final widths = <double, double>{};
      for (final b in boxes) {
        final top = (b.top * 10).round() / 10;
        widths.update(
          top,
          (w) => w + b.right - b.left,
          ifAbsent: () => b.right - b.left,
        );
      }
      final lines = widths.keys.toList()..sort();
      expect(lines.length, greaterThan(1));
      final longest = widths.values.reduce((a, b) => a > b ? a : b);
      // Balanced: the last line is not a stub.
      expect(widths[lines.last]!, greaterThan(longest * 0.5));

      // The time sits on the last line, with the last word, in one piece.
      TextBox boxOf(String part) {
        final i = plain.lastIndexOf(part);
        return paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: i, extentOffset: i + part.length),
            )
            .first;
      }

      final clock = RegExp(r'\d{1,2}:\d{2}\u00A0(am|pm)$').firstMatch(plain);
      expect(clock, isNotNull);
      expect(boxOf('day.').top, closeTo(boxOf(clock!.group(0)!).top, 0.5));
    });

    testWidgets('pause, then resume', (tester) async {
      await pumpAgents(tester, const AgentPage(agentId: 'sample-rider'));
      await tester.tap(find.text('Pause'));
      await settle(tester);
      expect(find.text('Resume'), findsOneWidget);
      expect(find.text('Paused'), findsOneWidget);
      expect(find.text('Paused by you.'), findsOneWidget);
      await tester.tap(find.text('Resume'));
      await settle(tester);
      expect(find.text('Pause'), findsOneWidget);
      expect(find.text('Running'), findsOneWidget);
    });

    testWidgets('stop asks first, closes trades and offers a rehire', (
      tester,
    ) async {
      await pumpAgents(tester, const AgentPage(agentId: 'sample-rider'));
      await tester.tap(find.text('Stop'));
      await settle(tester);
      expect(find.text('Stop Rider?'), findsOneWidget);
      expect(
        find.text(
          'It closes its 1 open trade at the market price and stops for good.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Stop and close'));
      await settle(tester);
      expect(find.text('Stopped'), findsOneWidget);
      expect(find.text('No open trades.'), findsOneWidget);
      expect(find.text('Hire Rider again'), findsOneWidget);
    });

    testWidgets('settings save only what changed', (tester) async {
      await pumpAgents(tester, const AgentPage(agentId: 'sample-rider'));
      expect(find.text('\$200.00 budget · Medium risk'), findsOneWidget);
      await tester.tap(find.text('Settings'));
      await settle(tester);
      await _tapVisible(tester, _text('Ask before each trade'));
      await _tapVisible(tester, _text('Save'));
      expect(find.text('Save'), findsNothing);
      expect(
        find.text('\$200.00 budget · Medium risk · asks first'),
        findsOneWidget,
      );
    });

    testWidgets('a paused agent says why', (tester) async {
      await pumpAgents(tester, const AgentPage(agentId: 'sample-carry'));
      expect(find.text('Paused · daily limit'), findsOneWidget);
      expect(
        find.text('Hit its daily loss limit. It starts again at 00:00 UTC.'),
        findsOneWidget,
      );
      expect(find.text('Resume'), findsOneWidget);
    });

    testWidgets('an agent that is gone says so', (tester) async {
      await pumpAgents(tester, const AgentPage(agentId: 'nope'));
      expect(
        find.text('This agent isn\'t in your list anymore.'),
        findsOneWidget,
      );
      expect(find.text('Pause'), findsNothing);
    });
  });
}
