/// The Terms and Conditions and the Privacy Policy, as shown in the app. The same text is
/// published on the website (web/terms.html and web/privacy.html): change both together, and
/// change [legalVersion] so players are asked to agree again.
library;

/// The date of the current Terms and Privacy Policy. A player agrees to this version.
const legalVersion = '2026-12-19.2';
const legalDate = '19 December 2026';

/// Who makes the game.
const studio = 'Imaginati';
const founders = ['Adhiraj', 'Dhruv'];

/// The co-founders, as shown in Settings → About, with their LinkedIn profiles.
const team = <({String name, String role, String linkedIn})>[
  (name: 'Adhiraj Jain', role: 'Co-founder, $studio', linkedIn: 'https://www.linkedin.com/in/adhiraj-jain-032800316/'),
  (
    name: 'Dhruv Tripathi',
    role: 'Co-founder, $studio',
    linkedIn: 'https://www.linkedin.com/in/dhruv-tripathi-b92920323/',
  ),
];

/// For questions, reports and support.
const contactEmail = 'imaginati.appdev@gmail.com';

/// Where the same pages are on the web.
const termsUrl = 'https://stormisland.vercel.app/terms.html';
const privacyUrl = 'https://stormisland.vercel.app/privacy.html';

typedef LegalSection = ({String heading, String body});

const terms = <LegalSection>[
  (
    heading: 'Agreeing to these terms',
    body:
        'Stormbound Isles is a game made by $studio. By signing in and playing you agree to these '
        'terms and to the Privacy Policy. If you do not agree, please do not use the game.',
  ),
  (
    heading: 'Who can play',
    body:
        'You must be 18 or older to make an account and play. By agreeing to these terms you '
        'confirm that you are. We delete any account we learn belongs to someone under 18.',
  ),
  (
    heading: 'Your account',
    body:
        'You sign in with a Google account. Keep it secure: you are responsible for what is done '
        'with your account. Pick a name and username that are not offensive, hateful, sexual, '
        'misleading or someone else\'s. We may change a name or username that breaks this rule.',
  ),
  (
    heading: 'Playing fair',
    body:
        'Do not cheat. That includes changing or modifying the game, using bots or scripts to '
        'play for you, reading or changing game data you are not meant to see, exploiting bugs, '
        'stalling or spoiling other people\'s matches on purpose, or making extra accounts to '
        'win against yourself. Do not harass, threaten or abuse other players. Do not try to '
        'break, overload or get around the security of the game or its servers. If you find a '
        'bug or a security problem, please tell us at $contactEmail instead of using it.',
  ),
  (
    heading: 'What happens if you break the rules',
    body:
        'We may reset your record, remove you from matches, or suspend or delete your account, '
        'with or without warning, if you break these terms or put other players or the game at '
        'risk.',
  ),
  (
    heading: 'The game belongs to us',
    body:
        'The game, its rules, art, music, sounds, names and code belong to $studio or the people '
        'who licensed them to us. You may play it for your own enjoyment. You may not copy, sell, '
        'or publish it, or make your own version of it, without our written permission.',
  ),
  (
    heading: 'Free to play',
    body:
        'The game is free. There are no purchases, ads or prizes, and nothing in the game, such '
        'as ranks or wins, has any money value.',
  ),
  (
    heading: 'Changes and availability',
    body:
        'We keep improving the game, so rules, features and these terms may change. When the '
        'terms change, the new version is shown in the game and you are asked to agree again. '
        'We try to keep the game running, but it may sometimes be unavailable, and we may stop '
        'it at any time.',
  ),
  (
    heading: 'No guarantees',
    body:
        'The game is provided "as is", without any guarantee that it is free of mistakes or '
        'always available. As far as the law allows, $studio is not responsible for any loss '
        'that comes from using the game, such as lost progress or a match that ends early. '
        'Nothing in these terms takes away rights you have under the law that cannot be '
        'taken away.',
  ),
  (
    heading: 'Ending your account',
    body:
        'You can stop playing and delete your account at any time: open your account, go to '
        'Settings and tap Delete account. That also withdraws your consent to the Privacy '
        'Policy.',
  ),
  (heading: 'Law', body: 'These terms are governed by the laws of India.'),
  (
    heading: 'Contact',
    body:
        'For questions, support, complaints, or to report a player, a bug or a security problem, '
        'write to $contactEmail.',
  ),
];

const privacy = <LegalSection>[
  (
    heading: 'Who we are',
    body:
        'Stormbound Isles is made by $studio, founded by Adhiraj Jain and Dhruv Tripathi in India. '
        'We decide what data the game stores and why, so under India\'s Digital Personal Data '
        'Protection Act, 2023 we are the "Data Fiduciary". This policy explains what the game '
        'stores about you, why, who can see it, how long we keep it, your rights, and how to '
        'delete it. The game has no ads, sells nothing and does not track you for advertising.',
  ),
  (
    heading: 'What we store',
    body:
        '• Your Google sign-in: your account id, name, email address and profile picture, from '
        'Google and Firebase Authentication. Your email is only used to sign you in and is never '
        'shown to other players.\n'
        '• Your player profile: display name, username, your Google picture or the emblem you '
        'choose, online matches played and won, and when you were last online.\n'
        '• Friends: your friend list, friend requests and invitations to private rooms.\n'
        '• Match history: for online matches you finished, when, whether you won, and who was at '
        'the table.\n'
        '• Online rooms: the names at the table, every move, the quick-chat lines and emotes '
        'chosen (from a fixed list; there is no free text chat), and when each device last '
        'checked in.\n'
        '• Your consent: which version of the Terms and this policy you agreed to, and when.\n'
        '• On your device only: your settings and a match you play on one device. These are '
        'never sent to us.',
  ),
  (
    heading: 'Why',
    body:
        'Only to run the game, with your consent: to sign you in, to seat you at online tables and '
        'keep every player\'s board the same, to show your profile, friends, invitations and '
        'match history, and to keep the game fair and secure. We do not use your data for '
        'anything else, and we only ask for what these purposes need.',
  ),
  (
    heading: 'Who can see it',
    body:
        '• Other signed-in players can see your profile and find you by username.\n'
        '• Players at your table, and anyone with the room\'s code, can see that room.\n'
        '• Only you can see your friend list and match history. A friend request or invitation '
        'is seen by the two people it is between.\n'
        '• We do not sell or share your data with anyone else.',
  ),
  (
    heading: 'Services we use',
    body:
        'Google Firebase (Authentication and Cloud Firestore) stores the data above for us. Vercel '
        'hosts the web version of the game. Google Sign-In signs you in. They process your data '
        'only on our behalf, and their servers may be outside India. All of it travels encrypted '
        '(HTTPS), and the database only lets each player read and change what the game needs.',
  ),
  (
    heading: 'Keeping and deleting your data',
    body:
        'Your account data is kept while you have an account. To delete it, open your account, '
        'go to Settings and tap Delete account. That removes your profile, username, friends, '
        'friend requests, invitations, match history, consent record and your sign-in. Online '
        'rooms, which hold the names at the table and the moves, are deleted automatically 400 '
        'days after the match was made, because the law asks us to keep such records for one '
        'year; until then they still show the name you had at that table, so the other players\' '
        'matches stay whole. If you stop playing, we will tell you before deleting an account '
        'that has been unused for three years. If you cannot sign in any more, write to '
        '$contactEmail from your Google account\'s email address, with your username, and we '
        'will delete your account within 30 days.',
  ),
  (
    heading: 'Children',
    body:
        'The game is only for people aged 18 or older. Under Indian law anyone under 18 is a '
        'child, and we do not knowingly collect data from children. If you believe someone under '
        '18 has an account, write to $contactEmail and we will delete it.',
  ),
  (
    heading: 'Your rights',
    body:
        '• See your data: open your account, go to Settings and tap Your data for a summary of '
        'everything stored about you, which you can copy. Write to us to also learn who it was '
        'shared with.\n'
        '• Correct it: change your name, username and picture in Settings, or write to us.\n'
        '• Delete it and withdraw consent: tap Delete account. Withdrawing is as easy as giving '
        'consent, and it does not affect what was done before.\n'
        '• Nominate someone: you can name a person to use these rights for you if you die or '
        'can no longer act. Write to us with their name and contact.\n'
        '• Complain: write to us first (see Grievances). If you are not happy with our answer, '
        'you can complain to the Data Protection Board of India.',
  ),
  (
    heading: 'Grievances',
    body:
        'Our contact for questions about your data, requests and complaints is the $studio '
        'team at $contactEmail. Write from the email address of your Google account and include '
        'your username, so we can check it is you. We reply within 7 days and settle every '
        'request or complaint within 30 days at the latest.',
  ),
  (
    heading: 'Security and breaches',
    body:
        'We protect your data with encryption, sign-in checks and database rules that limit who '
        'can read or change it, and we keep records that let us find and fix misuse. If a breach '
        'ever affects your data, we will tell you without delay, in the game or by email: what '
        'happened, what it may mean for you, what we are doing, and what you can do. We will '
        'also report it to the Data Protection Board of India as the law requires.',
  ),
  (
    heading: 'Changes and contact',
    body:
        'If this policy changes, the new version is shown in the game with a new date and you are '
        'asked to agree again. For any question or request about your data, write to '
        '$contactEmail.',
  ),
];
