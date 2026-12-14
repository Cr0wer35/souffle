"""The rules that count: a wrong count would choose the wrong provider."""
import unittest

from score import errors, of_others, right_voice, spread
from words import aligned, in_letters, normalized


def said(text, speaker="a", ms=0):
    return [{"text": word, "ms": ms + 300 * i, "speaker": speaker} for i, word in enumerate(text.split())]


def written(text, voice=0, start=0):
    words = text.split()
    return spread([{"text": text, "startMs": start, "endMs": start + 300 * len(words), "speakerIndex": voice}])


class Words(unittest.TestCase):
    def test_both_writings_give_the_same_words(self):
        for hand, model in [("euh j' ai vingt_quatre + mai @", "J’ai 24 mai."), ("parce_qu' il_y a", "Parce qu’il y a…"),
                            ("ben les in- ouais", "Ben les ouais"), ("quatre-vingt-dix-sept", "97"),
                            ("mille deux cents euros", "1 200 €"), ("le premier juin", "Le 1er juin"),
                            ("soixante et onze", "71"), ("dix heures trente", "10h30")]:
            self.assertEqual(normalized(hand), normalized(model), hand)

    def test_numbers(self):
        self.assertEqual([in_letters(n) for n in (0, 21, 80, 81, 200, 1000, 2500)],
                         ["zéro", "vingt et un", "quatre-vingts", "quatre-vingt un", "deux cents", "mille", "deux mille cinq cents"])

    def test_the_way_is_the_shortest(self):
        pairs = aligned("a b c d".split(), "a x c".split())
        self.assertEqual(pairs, [(0, 0), (1, 1), (2, 2), (3, None)])


class Score(unittest.TestCase):
    def test_wrong_missing_and_added_words_count(self):
        self.assertEqual(errors(said("un deux trois quatre"), written("un dos trois"))[0], 0.5)
        self.assertEqual(errors(said("un deux"), written("un deux"))[0], 0)

    def test_a_sentence_nobody_said_is_shown(self):
        _, invented, _ = errors(said("on y va"), written("on y va merci à tous au revoir"))
        self.assertEqual(invented, ["merci à tous au revoir"])
        self.assertEqual(errors(said("on y va"), written("on y va donc oui"))[1], [])

    def test_words_of_the_others_under_me(self):
        others = said("il faut un plan", "b", ms=1000)
        near, far = written("d'accord il faut un plan", start=900), written("il faut un plan", start=60_000)
        agreed = errors(said("d accord"), near)[2]
        self.assertEqual(of_others(near, agreed, others), 4)
        self.assertEqual(of_others(far, [], others), 0)

    def test_voices_take_their_best_name(self):
        agreed = [({"speaker": "a"}, {"voice": 1})] * 6 + [({"speaker": "b"}, {"voice": 0})] * 2 + [({"speaker": "b"}, {"voice": 1})] * 2
        self.assertEqual(right_voice(agreed), (0.8, 2))
        self.assertEqual(right_voice([({"speaker": "a"}, {"voice": 0}), ({"speaker": "b"}, {"voice": 0})]), (0.5, 1))


if __name__ == "__main__":
    unittest.main()
