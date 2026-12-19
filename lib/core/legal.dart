/// The Terms and Conditions and the Privacy Policy, as shown in the app. The same text is
/// published on the website (web/terms.html and web/privacy.html): change both together, and
/// change [legalVersion] so players are asked to agree again.
library;

/// The date of the current Terms and Privacy Policy. A player agrees to this version.
const legalVersion = '2026-12-19';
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
        'You must be at least 13 years old to make an account. If you are under the age of '
        'adulthood where you live, a parent or guardian must agree to these terms for you.',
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
        'Settings and tap Delete account.',
  ),
  (heading: 'Law', body: 'These terms are governed by the laws of India.'),
  (
    heading: 'Contact',
    body:
        'For questions, support, or to report a player, a bug or a security problem, write to '
        '$contactEmail.',
  ),
];

const privacy = <LegalSection>[
  (
    heading: 'Who we are',
    body:
        'Stormbound Isles is made by $studio. This policy explains what the game stores about '
        'you, why, who can see it, and how to delete it. The game has no ads, sells nothing and '
        'does not track you for advertising.',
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
        '• On your device only: your settings, that you agreed to the Terms, and a match you '
        'play on one device. These are never sent to us.',
  ),
  (
    heading: 'Why',
    body:
        'Only to run the game: to sign you in, to seat you at online tables and keep every '
        'player\'s board the same, to show your profile, friends, invitations and match history, '
        'and to keep the game fair.',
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
        'Google Firebase (Authentication and Cloud Firestore) stores the data above. Vercel hosts '
        'the web version of the game. Google Sign-In signs you in. All of it travels encrypted '
        '(HTTPS).',
  ),
  (
    heading: 'Keeping and deleting your data',
    body:
        'Your data is kept while you have an account. To delete it, open your account, go to '
        'Settings and tap Delete account. That removes your profile, username, friends, friend '
        'requests, invitations, match history and your sign-in. Rooms of past matches are kept so '
        'the other players\' matches stay whole; they still show the name you had at that table. '
        'If you cannot sign in any more, write to $contactEmail from your Google account\'s '
        'email address, with your username, and we will delete your account within 30 days.',
  ),
  (
    heading: 'Children',
    body:
        'The game is not made for children under 13, and we do not knowingly collect data from '
        'them. If you believe a child under 13 has an account, write to $contactEmail and we will '
        'delete it.',
  ),
  (
    heading: 'Changes and contact',
    body:
        'If this policy changes, the new version is shown in the game with a new date. For any '
        'question or request about your data, write to $contactEmail.',
  ),
];
