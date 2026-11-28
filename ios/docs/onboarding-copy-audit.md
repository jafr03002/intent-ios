# Onboarding copy audit

Every onboarding and first-week screen, against `onboarding-voice.md`: the coach does
the work, benefit before ask, at most about two short lines a page, calibration is "a
week of calibration" / "your first week".

**Applied** = changed on `feat/ios-ob-copy`. **Proposed** = the after text for a file
another workstream owns; apply it there. Rows marked "keep" are already fine.

## 1. Onboarding form (`Onboarding/OnboardingFormView.swift`, `IntentCore/Onboarding/OnboardingForm.swift`) — Proposed

| Screen / element | Before | After | Status |
|---|---|---|---|
| Mode step lede | Choose your mode - you can switch later in Settings. | Pick how you want to train. You can switch any time. | Proposed |
| Mode: AI Coach card | AI builds your program, monitors progress, and adjusts weekly based on your check-ins | I build your program and keep adjusting it as you train. | Proposed |
| Mode: Independent card | You're in control. Build your own program, log your sessions, and track progression yourself - no AI involved | You build the program and track it yourself. No AI. | Proposed |
| Name step | What should we call you? / Optional - you can change this later in Settings. | What should I call you? / (drop the lede, the field shows it's optional) | Proposed |
| Body stats lede | Optional - you can change this later in Settings. | These help me set your targets. All optional. | Proposed |
| Goal lede (AI) | Shapes your program and targets. Every option is built around building or keeping muscle. | I'll shape your plan around it. Every option keeps your muscle. | Proposed |
| Goal lede (Independent) | Sets the target your dashboard tracks against. Every option is built around building or keeping muscle. | Your dashboard tracks against it. | Proposed |
| Goal-weight sheet body | Saved as your long-term goal weight (now: 80 kg). You can skip this. | I'll plan toward it. Now: 80 kg. Skip if you're not sure. | Proposed |
| Goal-weight errors (`OnboardingForm.swift` 165-171) | You picked Gain weight, but 70 kg is below your current 80 kg - that's losing weight. Enter a target above 80 kg, or switch your goal to Lose weight. | 70 kg is below where you are now (80 kg). Pick a higher target, or switch to Lose weight. (mirror for the other two) | Proposed |
| Experience lede | Honest answers lead to better programs. | So I pitch the sessions at the right level. | Proposed |
| Activity lede | Outside of training - this tells your coach how much you recover and burn. | Outside the gym. It tells me how much you burn and recover. | Proposed |
| Activity notice | Not sure? Your phone's built-in step tracker (Apple Health, Google Fit, Samsung Health) shows your daily average. | Not sure? The Health app shows your daily step average. | Proposed |
| Training days lede | How many days can you commit to? | How many days a week suit you? | Proposed |
| Rest days lede | You picked 4 training days - choose the days you'd like to keep free. Optional. | Any days you'd like to keep free? | Proposed |
| Rest days "none" hint | No preference - your coach schedules your days. | No preference? I'll spread them out. | Proposed |
| Rest days too many | Too many rest days to program around your 4 training days - remove one to continue. | That leaves too few days for 4 sessions. Drop one. | Proposed |
| Rest days at max | You've picked the most rest days we can plan around your 4 training days. | That's as many as I can fit around 4 sessions. | Proposed |
| Equipment lede | Select everything you have access to, or just "Full gym" if that covers it - it's a single choice that can't be combined with the others. | What can you use? "Full gym" covers everything. | Proposed |
| Details step | A bit more for your AI coach / Optional - helps tailor your program. | Anything I should work around? / All optional. | Proposed |
| Priority muscles lede | Pick up to 3. Extra volume goes here. | Up to 3. I'll give them extra sets. | Proposed |
| Targets step (Independent) | What you're aiming for day to day. We've suggested a starting point - adjust anything, or skip and set it later. | A starting point for each day. Change anything, or skip it. | Proposed |
| Targets notice | You can change these anytime from your dashboard. | (drop: the lede already says it) | Proposed |
| Review step (AI) | Ready to build your program / Here's what your AI coach will use. | Ready when you are. / Here's what I'll build from. | Proposed |
| Review step (Independent) | You're all set / Your profile is ready. Head to My Program to build your first program. | You're all set. / Build your first program from My Program. | Proposed |
| Review buttons footnote | You can generate your program any time from My Program. | keep | — |
| Review error | Something went wrong. Please try again. | That didn't save. Try again? | Proposed |

## 2. Generating screen (`Onboarding/OnboardingLetter.swift`) — Proposed

| Element | Before | After | Status |
|---|---|---|---|
| Title | Building your program | Building your plan | Proposed |
| Status lines | Laying out the schedule… / Setting up workouts… / Structuring your split… / Balancing muscle groups… / Dialing in sets and reps… / Almost there… | Laying out your week… / Picking your exercises… / Balancing your muscles… / Setting your sets and reps… / Almost there… (five; "workouts" and "split" said the same thing) | Proposed |

## 3. Post-generation deck (`OnboardingDeckView.swift`, `IntentCore/Onboarding/PresentationDeck.swift`) — Applied

| Page / element | Before | After | Status |
|---|---|---|---|
| Letter headline | Sam, your plan is ready. | keep | — |
| Letter body | Four days a week, upper / lower. You're heading into a bulk toward 80 kg, with extra focus on your chest. | I've built you four days a week to bulk toward 80 kg, with extra for your chest. (maintenance: "…four days a week at maintenance.") | Applied |
| Program head | Built around your chest. An upper / lower split on the four days you have. About an hour a session. | I've set up an upper / lower split on the four days you have. (+ " I've picked exercises that work around your injury." when there is one) | Applied |
| Program week-grid footnote | 4 training days a week, on the days you kept free. / …with rest spread between them. | On the days you kept free. / I've spread rest days in between. | Applied |
| Journey head | Start with a week of calibration, then a bulk all the way to 80 kg. | A week of calibration so I can learn how you train, then a bulk to 80 kg. | Applied |
| Journey rail, calibration | Calibration 1 wk | Calibration a week (any one-week phase) | Applied |
| Volume head | 62 hard sets a week, spread across every muscle. / …with extra for your chest. | I've spread 62 hard sets a week across every muscle. / I've planned 62 hard sets a week, with extra for your chest. | Applied |
| Happy body | You can change anything before you start. Once you're training, your coach adjusts it from your real sessions. | Once you're training, I'll keep tuning it from your real sessions. ("Tweak something" below already says you can change it) | Applied |
| Happy error | Something went wrong rebuilding your program. Please try again. | I couldn't rebuild your program just now. Try again? | Applied |
| Tweak sheet lede | Pick anything that applies, or just leave a note. Your coach rebuilds it. | Pick anything, or leave a note. I'll rebuild it. | Applied |
| Tweak sheet nudge | Programs improve as you train - consider starting and adjusting from real sessions instead of regenerating again. | I tune it from your real sessions, so starting now often beats another rebuild. | Applied |
| Dock labels | Show me / Next / Yes, let's go / Not quite? Tweak something | keep | — |

## 4. Start day (`OnboardingCommitmentView.swift`) — Applied

| Element | Before | After | Status |
|---|---|---|---|
| Head | Start day / Scroll to the day you want to begin. | Start day / When do you want to start? I'll line your first week up from there. | Applied |
| Gate, tags, button | Pick a later date / TODAY / RECOMMENDED / Start Mon 2 Dec | keep | — |

## 5. Dashboard before the start date (`Dashboard/DashboardCalibration.swift`) — Applied

| Element | Before | After | Status |
|---|---|---|---|
| Lock card | You chose to start on Mon, Dec 2 but you can start today. | Your plan starts Mon 2 Dec. Want to start today instead? | Applied |
| Lock error | Couldn't update your start date. Please try again. | I couldn't move your start date. Try again? | Applied |
| Walkthrough takeover | — | not audited: being removed from the route | — |

## 6. Calibration briefing (`IntentCore/Log/LogScreenRules.swift`, `Log/CalibrationBriefingScreen.swift`) — Applied

Six cards down to three.

| Card | Before | After | Status |
|---|---|---|---|
| Intro (card 1) | Great, you're starting a session. Since you're in calibration, keep these things in mind: | Two quick things for your first week. | Applied |
| 1 | No logging this week / Your main focus is finding the machines and giving honest feedback on whatever happens during your sessions. | This week, just train. / I'll handle the numbers. Find your machines and keep a few reps in the tank. | Applied |
| (merged into 1) | Don't train at max effort / Leave a few reps in the tank and focus on execution. Going all in during the first week isn't the goal - once you're ready after the review, we go all in. | — | Applied (removed) |
| 2 | The order isn't strict / Follow the exercise order as well as you can, but it isn't the end of the world… | Something off? Tell me. / The order can bend. Add a note on any exercise and I'll adjust it. | Applied |
| (merged into 2) | Leave a note if something gets in the way / Add a note on that exercise. Your coach will read it and make adjustments if needed. | — | Applied (removed) |
| (removed) | Afterwards, write anything that comes to mind / When you finish, you'll get a box… | — (the finish sheet asks for itself) | Applied (removed) |
| Last card | Good luck! / Tick each set off as you go. | Good luck. / Tick each set off as you go. | Applied |

## 7. Calibration finish sheet (`Log/LogSheets.swift`) — Applied

| Element | Before | After | Status |
|---|---|---|---|
| Title | Good job | Nice work | Applied |
| Prompt | Anything on your mind about this session? | Anything I should know about this session? | Applied |
| Placeholder | Write anything: the gym was busy, the session ran long, a machine was missing... | The gym was busy, a machine was missing, it ran long... | Applied |
| Footnote | Your coach reads this at your calibration review. | I'll read it when I put your review together. | Applied |
| Secondary button | Finish without a note | Nothing to add | Applied |

## 8. Dashboard in the first week (`Dashboard/DashboardScreen.swift`, `IntentCore/Dashboard/GreetingLines.swift`, `DashboardPieces.swift`) — Proposed

`DashboardPieces.swift` holds only layout pieces (title, eyebrow, phase pill, hero action label); its words come from `DashboardScreen.swift`, covered here.

| Element | Before | After | Status |
|---|---|---|---|
| Greeting eyebrow | Good morning / afternoon / evening | keep | — |
| Greeting line, session lines (`GreetingLines`) | "Nothing logs Upper A for you. Show up and get stronger." / "Upper A is waiting. Time to put in the work." | Drop the two pushy ones. Keep "Ready for Upper A?", "Upper A today - go and beat last time." In calibration, use one line: "Upper A today. Just get a feel for it." | Proposed |
| Greeting line, generic | Time to put in the work. / Show up. Get stronger. | Drop both; keep "Ready to start your workout?", "Let's get moving.", "Your workout is waiting." | Proposed |
| Greeting line, no program | Start logging your workouts here and get to work. | Your program will show up here. | Proposed |
| Greeting line, stats only | Week 1 of your program. | In calibration: "Your first week." | Proposed |
| Hero stat | 1 / Current week | In calibration: "First" / "Week" (or hide the stat) — no "1" | Proposed |
| Hero CTA, no program (AI) | Generate a program / Your coach writes it from your answers | Build my program / I'll write it from your answers | Proposed |
| Narrative header | Calibration · Week 1 of 1 | Calibration · Your first week (never "of 1") | Proposed |
| Narrative rows | Calorie target / Step target | keep | — |
| Check-in banner | Time for your weekly check-in / Your AI coach will adjust next week's program based on your answers | Check-in time / Two minutes, and I'll tune next week for you. (not shown in calibration: the first check-in is a week after the review) | Proposed |
| Progress empty | Log your bodyweight to start tracking progress | Log your weight and I'll track the trend. | Proposed |

## Information load

Facts that were told twice or too early, and where each one lives now (or should).

| Fact | Was told on | Lives on |
|---|---|---|
| Focus muscles | Letter, Program head, Volume head | Letter (summary) and Volume (where the extra sets show). Cut from Program. **Applied** |
| Split | Letter, Program head | Program. Cut from the letter. **Applied** |
| Session length | Program head ("About an hour a session") and the Sessions label ("about an hour each") | Sessions label only. **Applied** |
| Training days count | Letter, Program head, week-grid footnote ("4 training days a week") | Letter and Program head; the grid shows the days, so its footnote just says how they were placed. **Applied** |
| What calibration is for | Journey (no reason given), briefing card 1 ("finding the machines and giving honest feedback"), Happy page | Journey says it once ("so I can learn how you train"). The briefing only says how to train this week. **Applied** |
| Rest and effort rules (reps in the tank, order, notes) | Briefing, five cards, the day you start | Briefing, two cards. Not before the start day: nobody needs them until they're at the gym. **Applied** |
| The end-of-session note | Briefing card 5 announced it, then the finish sheet asked for it | Finish sheet only. **Applied** |
| "You can change this later" | Mode, Name and Body stats ledes; Targets lede and notice; Happy page | Once per screen at most. Drop it where the field is visibly optional; Happy page now leans on "Tweak something". Form rows **Proposed**, Happy **Applied** |
| Review / check-in machinery | Briefing ("once you're ready after the review, we go all in"), finish sheet, dashboard check-in banner | Finish sheet footnote only during the first week. The review and check-ins are explained when they arrive, not ahead. Briefing **Applied**, dashboard **Proposed** |
| Week counts during calibration | Journey rail "1 wk", dashboard "Week 1 of 1", hero "Current week 1" | "a week" / "your first week". Rail **Applied**, dashboard **Proposed** |
