"""Pins the exact compatibility outputs. The Flutter client ports this algorithm for demo data and asserts the
same values in app/test/demo_test.dart; if you change weights here, change both."""
from app.models import Profile
from app.services.matching import compute


def P(intention, interests, values, lifestyle):
    return Profile(user_id=1, display_name="x", relationship_intention=intention, interests=interests,
                   personality={"values": values}, lifestyle=lifestyle)


def test_goals_compatible_plus_overlaps():
    c = compute(P("serious_relationship", ["travel", "hiking", "jazz"], ["honesty", "kindness"], {"smoking": "Never", "drinking": "Socially"}),
                P("long_term_partner", ["travel", "hiking", "cooking"], ["honesty", "family"], {"smoking": "Never", "drinking": "Never"}))
    assert c.score == 52 and c.signals == {"intention": 17, "interests": 23, "values": 7, "lifestyle": 5}
    assert c.reasons == ["Your relationship goals are compatible", "Shared interests: hiking, travel", "Shared values: honesty", "Similar lifestyle: smoking"]


def test_same_goal_small_overlap_in_large_union():
    c = compute(P("casual_dating", ["music"], [], {}), P("casual_dating", ["music", "art", "tech", "yoga", "coffee", "pets", "gaming"], [], {}))
    assert c.score == 45 and c.signals == {"intention": 35, "interests": 10}


def test_caps_and_incompatible_goals():
    ints, vals, life = ["travel", "hiking", "cooking", "art"], ["honesty", "kindness", "humor", "growth"], {"a": "1", "b": "2", "c": "3"}
    c = compute(P("friendship", ints, vals, life), P("serious_relationship", ints, vals, life))
    assert c.score == 65 and "intention" not in c.signals


def test_no_declared_data_scores_zero_with_no_reasons():
    c = compute(P(None, [], [], {}), P(None, [], [], {}))
    assert c.score == 0 and c.reasons == []
