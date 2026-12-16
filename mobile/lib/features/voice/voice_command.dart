import '../home/destinations.dart';

/// What the person wants. Nothing here changes anything: adding to a sale is
/// confirmed on screen first.
sealed class VoiceCommand {
  const VoiceCommand();
}

class OpenPlace extends VoiceCommand {
  final Destination place;
  const OpenPlace(this.place);
}

class AskQuestion extends VoiceCommand {
  final String question;
  const AskQuestion(this.question);
}

class FindProduct extends VoiceCommand {
  final String words;
  const FindProduct(this.words);
}

const _openStarts = ['open ', 'go to ', 'show me ', 'show '];
// Sinhala and Tamil put the verb last.
const _openEnds = [' විවෘත කරන්න', ' පෙන්වන්න', ' திற', ' திறக்கவும்', ' காட்டு'];
const _findStarts = ['search for ', 'search ', 'find ', 'add ', 'sell '];
const _findEnds = [' සොයන්න', ' එකතු කරන්න', ' தேடு', ' சேர்'];
const _questionStarts = ['what', 'which', 'who', 'how', 'why', 'sales', 'profit'];
const _otherNames = {
  'new sale': Destination.pos,
  'till': Destination.pos,
  'point of sale': Destination.pos,
  'stock': Destination.inventory,
  'history': Destination.history,
  'staff': Destination.employees,
};

/// [names] are extra spoken names for places, such as translated labels.
VoiceCommand parseCommand(String heard, String role, {Map<String, Destination> names = const {}}) {
  var said = heard.trim().toLowerCase();
  if (said.endsWith('.') || said.endsWith('?')) said = said.substring(0, said.length - 1);
  final places = {
    ..._otherNames,
    for (final d in Destination.values) ...{d.label.toLowerCase(): d, d.shortLabel.toLowerCase(): d},
    for (final e in names.entries) e.key.toLowerCase(): e.value,
  };

  String strip(String text, List<String> starts, List<String> ends) {
    for (final s in starts) {
      if (text.startsWith(s)) return text.substring(s.length).trim();
    }
    for (final e in ends) {
      if (text.endsWith(e)) return text.substring(0, text.length - e.length).trim();
    }
    return text;
  }

  final bare = strip(said, _openStarts, _openEnds);
  final place = places[bare];
  if (place != null && place.allows(role)) return OpenPlace(place);

  final wanted = strip(said, _findStarts, _findEnds);
  if (wanted != said) return FindProduct(wanted);
  if (isManager(role) && _questionStarts.any((q) => said.startsWith('$q ') || said.startsWith("$q's "))) return AskQuestion(heard.trim());
  return FindProduct(said);
}
