import unittest
from unittest.mock import Mock

import numpy as np

from pixy import compose, render


class RenderTests(unittest.TestCase):
    def test_padding_is_cropped_before_centering(self):
        image = np.zeros((16, 16), dtype=int)
        image[1:4, 10:15] = 4
        image[2, 12] = 1
        self.assertEqual(
            render(image, 20, 6, 3),
            {"left": 18, "top": 5, "rows": ["#####", "#.#.#", "#####"]},
        )

    def test_small_edge_sprite_is_not_clipped(self):
        image = np.full((16, 16), 3)
        for x, y, left, top in [(0, 0, 0, 0), (43, 10, 40, 7)]:
            out = render(image, x, y, 4)
            self.assertEqual((out["left"], out["top"]), (left, top))
            self.assertEqual(out["rows"], ["####", "#..#", "#..#", "####"])

    def test_very_wide_sprite_keeps_aspect_ratio(self):
        out = render(np.full((1, 16), 2), 8, 5, 11)
        self.assertEqual((out["left"], out["top"]), (0, 4))
        self.assertEqual(out["rows"], ["#" * 44, "#" + "." * 42 + "#", "#" * 44])

    def test_invalid_or_empty_input(self):
        with self.assertRaises(ValueError):
            render(np.zeros((16, 16)), 22, 5, 11)
        for args in [(44, 1, 5), (1, -1, 5), (2, 2, 12), (False, 1, 1), (2, 1, 0)]:
            with self.assertRaises(ValueError):
                render(np.ones((16, 16)), *args)


def request(x, y=5, height=11):
    return {"subject": "sample", "x": x, "y": y, "height": height}


class CompositionTests(unittest.TestCase):
    def setUp(self):
        self.artist = Mock()
        self.artist.generate.return_value = np.full((16, 16), 3)

    def test_exact_and_vertically_separated_positions_are_untouched(self):
        result = compose(self.artist, [request(14, 2, 4), request(14, 8, 4)])
        self.assertEqual(result["placed"], result["original"])
        self.assertEqual([tile["top"] for tile in result["placed"]], [0, 6])

    def test_collision_moves_both_minimally_without_changing_their_ink(self):
        result = compose(self.artist, [request(22), request(5), request(30)])
        self.assertEqual([t["left"] for t in result["original"]], [17, 0, 25])
        self.assertEqual([t["left"] for t in result["placed"]], [15, 0, 27])
        for before, after in zip(result["original"], result["placed"]):
            self.assertEqual(before["rows"], after["rows"])

    def test_equal_centers_preserve_repeated_sprites_and_order(self):
        tiles = compose(self.artist, [request(22)] * 3)["placed"]
        self.assertEqual([t["left"] for t in tiles], [5, 17, 29])

    def test_exact_fit_preserves_height_before_adding_a_gap(self):
        self.artist.generate.return_value = np.full((8, 16), 3)
        tiles = compose(self.artist, [request(22)] * 2)["placed"]
        self.assertEqual([t["left"] for t in tiles], [0, 22])
        self.assertEqual([len(t["rows"]) for t in tiles], [11, 11])

    def test_crowded_row_downsizes_using_the_same_generated_sprites(self):
        tiles = compose(self.artist, [request(22)] * 5)["placed"]
        self.assertEqual(self.artist.generate.call_count, 5)
        self.assertEqual(len(tiles), 5)
        edge = 0
        for t in tiles:
            self.assertGreaterEqual(t["left"], edge)
            self.assertIn(len(t["rows"]), [8, 9])
            edge = t["left"] + len(t["rows"][0])
        self.assertLessEqual(edge, 44)

    def test_impossible_layout_fails_without_losing_an_object(self):
        self.artist.generate.return_value = np.full((1, 16), 3)
        with self.assertRaisesRegex(ValueError, "No visible"):
            compose(self.artist, [request(22)] * 3)

    def test_invalid_plan_rejected_before_rendering_anything(self):
        for plan in [
            [],
            [request(2)] * 9,
            [request(2), request(44)],
            [{"x": 1}],
            [None],
            [dict(request(2), subject="  ")],
        ]:
            with self.assertRaises(ValueError):
                compose(self.artist, plan)
        self.artist.generate.assert_not_called()


if __name__ == "__main__":
    unittest.main()
