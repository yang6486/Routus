import io
import json
import secrets
import unittest
from datetime import timedelta
from unittest.mock import patch
from urllib.error import HTTPError

from backend import lambda_function as api
from backend.tests.test_activity_candidates import NOW, venue
from backend.tests.test_activity_ranking import evaluated
from backend.tests.test_recommendation_context import KEY_NAME


def comparison(key):
    return {"placeID": key, "activityID": f"{key}:rest:0"}


def explanation(**changes):
    return {
        "placeID": "a", "activityID": "a:rest:0", "reason": "잠시 쉬기 좋아요.",
        "steps": [{"minutes": 5, "text": "주위를 둘러보세요."},
                  {"minutes": 20, "text": "편하게 쉬세요."}],
        "keywords": ["휴식"], "comparisons": [comparison("d")], **changes,
    }


def expected_detail(**changes):
    return explanation(comparisons=[{
        **comparison("d"),
        "advantage": "1인당 1,500원을 아낄 수 있어요.",
        "tradeoff": "현장 활동에 5분 더 필요해요.",
    }], **changes)


def gemini_response(output, finish="STOP"):
    result = io.StringIO(json.dumps({"candidates": [{
        "finishReason": finish, "content": {"parts": [{"text": json.dumps(output)}]},
    }]}))
    result.status = 200
    return result


class DetailFixture(unittest.TestCase):
    def setUp(self):
        env = patch.dict("os.environ", {KEY_NAME: secrets.token_hex(32), "GEMINI_API_KEY": "test"})
        env.start()
        self.addCleanup(env.stop)

    def request(self, rain=True, consent=True, fallback=False, durations=(25, 20, 20, 20)):
        places = [venue(key, price=i * 500, durations=(minutes,))
                  for i, (key, minutes) in enumerate(zip("abcdefghij", durations))]
        if len(places) > 1:
            places[1]["activities"][0]["name"] = "차 마시기"
        routes = [(0, [(0, "same_location")] * len(places))]
        with patch.object(api, "walking_batches", return_value=routes):
            search, candidates = evaluated(places, preferredActivityTypes=["rest"])
        choices = {p["id"]: (p["id"] + ":rest:0", "목록 이유") for p in places}
        result = api.ranked_activity_result(search, candidates, {} if fallback else choices, rain, NOW)
        return {
            "detailContext": result["detailContext"], "placeID": "a", "activityID": "a:rest:0",
            "hiddenPlaceIDs": [], "allowPersonalization": consent,
        }


class DetailGenerationTests(DetailFixture):
    def generate(self, request, output):
        summary = api.verify_detail_request(request, NOW)
        with patch.object(api, "urlopen", return_value=gemini_response(output)) as send:
            result = api.request_activity_detail(summary, None)
        body = json.loads(send.call_args.args[0].data)
        data = json.loads(body["contents"][0]["parts"][0]["text"])
        return result, data, body["generationConfig"]["responseJsonSchema"]

    def test_ten_results_fourth_rank_comparison_and_25_minutes(self):
        request = self.request(durations=(25,) + (20,) * 9)
        output = explanation(personalization="선호하는 휴식 활동이에요.")
        result, data, schema = self.generate(request, output)
        self.assertEqual(result, expected_detail(personalization=output["personalization"]))
        self.assertEqual(data["onsiteMinutes"], 25)
        self.assertEqual(data["selected"]["estimatedCostKRWPerPerson"], 0)
        self.assertEqual([c["rank"] for c in data["candidates"]], list(range(2, 11)))
        self.assertEqual(data["preferredActivityTypes"], ["휴식"])
        self.assertEqual(data["selected"]["activityType"], "휴식")
        self.assertEqual(data["candidates"][0]["activityType"], "휴식")
        self.assertTrue(data["isRaining"])
        self.assertIn("personalization", schema["properties"])
        self.assertEqual(schema["properties"]["comparisons"]["items"]["required"], ["placeID", "activityID"])
        self.assertNotIn("차 마시기", json.dumps(data, ensure_ascii=False))
        self.assertNotIn("personalization", schema["required"])
        for key in ("signature", "summary", "searchID", "deadline", "latestArrivalAt", "requestedAt"):
            self.assertNotIn(key, json.dumps(data))

    def test_roastery_time_and_localized_preferences_keep_original_ids(self):
        summary = api.verify_detail_request(self.request(), NOW)
        summary.update(activityTypes=["rest"], preferredActivityTypes=["rest", "food"])
        summary["selected"].update(
            name="온기 로스터리", activityName="바닐라 크림 라테 맛보기",
            walkingDurationSeconds=170, estimatedCostKRWPerPerson=5500,
        )
        output = explanation(steps=[
            {"minutes": 5, "text": "바닐라 크림 라테를 주문해 보세요."},
            {"minutes": 15, "text": "크림과 커피의 맛을 천천히 느껴 보세요."},
            {"minutes": 5, "text": "음료를 마무리하고 다음 일정을 준비해요."},
        ], personalization="음료를 천천히 즐기면서 쉬어 보세요.")
        with patch.object(api, "generate_gemini_json", return_value=json.load(gemini_response(output))) as send:
            self.assertEqual(api.request_activity_detail(summary, None), {
                **output, "comparisons": [{
                    **comparison("d"),
                    "advantage": "온기 로스터리에서는 ‘바닐라 크림 라테 맛보기’를 즐길 수 있어요.",
                    "tradeoff": "1인당 4,000원이 더 들어요. 편도 도보 시간이 2분 50초 더 길어요. 현장 활동에 5분 더 필요해요.",
                }],
            })
        data = send.call_args.args[0]
        self.assertEqual(data["activityTypes"], ["휴식"])
        self.assertEqual(data["preferredActivityTypes"], ["휴식", "먹거리"])
        self.assertEqual(data["selected"]["walkingTimeText"], "2분 50초")
        self.assertEqual(data["selected"]["estimatedCostKRWPerPerson"], 5500)
        self.assertEqual(data["selected"]["activityID"], "a:rest:0")
        self.assertEqual(data["onsiteMinutes"], 25)
        self.assertEqual(summary["preferredActivityTypes"], ["rest", "food"])
        self.assertEqual(set(api.DETAIL_ACTIVITY_LABELS), api.ACTIVITY_TYPES)

    def test_roastery_comparison_ignores_swapped_menu_and_price_claims(self):
        for consent in (True, False):
            summary = api.verify_detail_request(self.request(consent=consent), NOW)
            summary["selected"].update(
                name="온기 로스터리", activityName="바닐라 크림 라테 맛보기",
                walkingDurationSeconds=170, estimatedCostKRWPerPerson=5500,
            )
            alternative = summary["candidates"][0]
            alternative.update(
                name="온기 디저트 바", activityName="얼그레이와 버터 쿠키 맛보기",
                estimatedCostKRWPerPerson=12000, estimatedDurationSeconds=1500,
                walkingDurationSeconds=170, eventTitle="쿠키 시식회",
            )
            output = explanation(comparisons=[{
                **comparison("b"), "advantage": "비비디한 쿠키", "tradeoff": "비용이 더 높아요.",
            }])
            with patch.object(api, "urlopen", return_value=gemini_response(output)) as send:
                result = api.request_activity_detail(summary, None)
            data = json.loads(send.call_args.args[0].data)["contents"][0]["parts"][0]["text"]
            self.assertIn("바닐라 크림 라테", data)
            self.assertNotIn("쿠키", data)
            self.assertNotIn("디저트 바", data)
            self.assertEqual(result["comparisons"], [{
                **comparison("b"), "advantage": "1인당 6,500원을 아낄 수 있어요.",
                "tradeoff": "‘얼그레이와 버터 쿠키 맛보기’에 관심이 있다면 온기 디저트 바도 좋아요.",
            }])

    def test_price_walk_and_activity_differences_reverse_with_selection(self):
        summary = api.verify_detail_request(self.request(), NOW)
        selected, other = summary["selected"], summary["candidates"][0]
        selected.update(walkingDurationSeconds=170, estimatedCostKRWPerPerson=5500)
        other.update(walkingDurationSeconds=95, estimatedCostKRWPerPerson=12000)
        forward = api.detail_comparison(selected, other)
        self.assertEqual(forward["advantage"], "1인당 6,500원을 아낄 수 있어요.")
        self.assertEqual(forward["tradeoff"], "편도 도보 시간이 1분 15초 더 길어요. 현장 활동에 5분 더 필요해요.")
        reverse = api.detail_comparison(other, selected)
        self.assertEqual(reverse["advantage"], "편도 도보 시간이 1분 15초 더 짧아요. 현장 활동에 5분 덜 걸려요.")
        self.assertEqual(reverse["tradeoff"], "1인당 6,500원이 더 들어요.")

    def test_unknown_price_is_not_free_and_equal_times_are_omitted(self):
        summary = api.verify_detail_request(self.request(), NOW)
        selected, other = summary["selected"], summary["candidates"][0]
        other["estimatedDurationSeconds"] = selected["estimatedDurationSeconds"]
        self.assertIn("500원", api.detail_comparison(selected, other)["advantage"])
        del other["estimatedCostKRWPerPerson"]
        for first, second in ((selected, other), (other, selected)):
            comparison_text = api.detail_comparison(first, second)
            self.assertIn(first["activityName"], comparison_text["advantage"])
            self.assertIn(second["activityName"], comparison_text["tradeoff"])
            for field in ("advantage", "tradeoff"):
                self.assertNotRegex(comparison_text[field], r"무료|원|도보|0분|0초")
        other["activityName"] = selected["activityName"]
        self.assertIsNone(api.detail_comparison(selected, other))

    def test_two_comparisons_keep_their_own_differences(self):
        summary = api.verify_detail_request(self.request(), NOW)
        output = explanation(comparisons=[comparison("d"), comparison("b")])
        first, second = api.validated_detail(output, summary)["comparisons"]
        self.assertEqual((first["placeID"], second["placeID"]), ("d", "b"))
        self.assertIn("1,500원", first["advantage"])
        self.assertEqual(second["advantage"], "1인당 500원을 아낄 수 있어요.")

    def test_raw_codes_or_repeated_reason_only_remove_personalization(self):
        summary = api.verify_detail_request(self.request(), NOW)
        for text in ("선호 기록에 포함된 rest와 food 유형", "REST를 즐겨요.", explanation()["reason"]):
            with self.subTest(text=text):
                result = api.validated_detail(explanation(personalization=text), summary)
                self.assertEqual(result, expected_detail())

    def test_no_weather_or_consent_and_hidden_places(self):
        request = self.request(rain=None)
        request.pop("allowPersonalization")
        request["hiddenPlaceIDs"] = ["b", "c", "d"]
        result, data, schema = self.generate(request, explanation(comparisons=[], personalization="제외"))
        self.assertEqual(result, explanation(comparisons=[]))
        self.assertEqual(data["candidates"], [])
        self.assertNotIn("preferredActivityTypes", data)
        self.assertNotIn("personalization", schema["properties"])
        self.assertNotIn("isRaining", data)

    def test_reject_invalid_steps_text_and_selection(self):
        summary = api.verify_detail_request(self.request(), NOW)
        cases = [
            {"placeID": "b"}, {"activityID": "b:rest:0"}, {"reason": " "},
            {"keywords": [None]}, {"keywords": []}, {"steps": []},
            {"steps": [{"minutes": 25, "text": ""}]},
        ]
        for minutes in (24, 26, 25.0, True, None, -1, 0):
            cases.append({"steps": [{"minutes": minutes, "text": "쉬어요."}]})
        for changes in cases:
            with self.subTest(changes=changes), self.assertRaises(api.RecommendationError):
                api.validated_detail(explanation(**changes), summary)

    def test_reject_self_hidden_unknown_mismatched_duplicate_or_excess_comparisons(self):
        summary = api.verify_detail_request(dict(self.request(), hiddenPlaceIDs=["c"]), NOW)
        for items in (
            [comparison("a")], [comparison("c")], [comparison("z")],
            [dict(comparison("d"), activityID="b:rest:0")], [comparison("d")] * 2,
            [comparison(key) for key in "bcd"], [None],
        ):
            with self.subTest(items=items), self.assertRaises(api.RecommendationError):
                api.validated_detail(explanation(comparisons=items), summary)


class DetailHandlerTests(DetailFixture):
    def setUp(self):
        super().setUp()
        for name in ("load_place_data", "get_rain_status", "walking_time_seconds"):
            guard = patch.object(api, name, side_effect=AssertionError(name))
            guard.start()
            self.addCleanup(guard.stop)
        remote = patch.object(api, "urlopen")
        self.send = remote.start()
        self.addCleanup(remote.stop)

    def invoke(self, request, elapsed=0, **route):
        event = route or {"routeKey": "POST /recommendations/detail"}
        event["body"] = json.dumps(request)
        with patch.object(api, "datetime", wraps=type(NOW)) as clock:
            clock.now.side_effect = [NOW, NOW + timedelta(seconds=elapsed)]
            result = api.lambda_handler(event, None)
        return result["statusCode"], json.loads(result["body"])

    def test_search_response_to_detail_including_fallback(self):
        for fallback in (False, True):
            self.send.return_value = gemini_response(explanation())
            request = self.request(fallback=fallback)
            self.assertEqual(self.invoke(request), (200, expected_detail()))
        self.assertEqual(self.send.call_count, 2)

    def test_http_api_and_rest_paths(self):
        for route in (
            {"rawPath": "/recommendations/detail", "requestContext": {"http": {"method": "POST"}}},
            {"path": "/recommendations/detail", "httpMethod": "POST"},
            {"requestContext": {"routeKey": "POST /recommendations/detail"}},
        ):
            self.send.return_value = gemini_response(explanation())
            self.assertEqual(self.invoke(self.request(), **route), (200, expected_detail()))
        code, _ = self.invoke(self.request(), rawPath="/recommendations/detail", httpMethod="GET")
        self.assertEqual(code, 405)
        self.assertEqual(self.send.call_count, 3)

    def test_invalid_requests_never_generate(self):
        request = self.request()
        bad = dict(request["detailContext"])
        bad["summary"] += " "
        for body in (
            None, [], {}, dict(request, detailContext=bad), dict(request, activityID="b:rest:0"),
            dict(request, hiddenPlaceIDs=["a"]), dict(request, isRaining=False),
        ):
            code, result = self.invoke(body)
            self.assertEqual((code, result["error"]["code"]), (400, "invalid_request"))
        self.send.assert_not_called()

    def test_missing_signing_configuration(self):
        request = self.request()
        with patch.dict("os.environ", {KEY_NAME: ""}):
            code, result = self.invoke(request)
        self.assertEqual((code, result["error"]["code"]), (503, "detail_unavailable"))
        self.send.assert_not_called()

    def test_expired_before_generation_skips_gemini(self):
        request = self.request()
        with patch.object(api, "datetime", wraps=type(NOW)) as clock:
            clock.now.return_value = NOW + timedelta(minutes=6)
            result = api.lambda_handler({
                "routeKey": "POST /recommendations/detail", "body": json.dumps(request),
            }, None)
        self.assertEqual(result["statusCode"], 410)
        self.assertEqual(json.loads(result["body"])["error"]["code"], "activity_expired")
        self.send.assert_not_called()

    def test_selected_activity_expires_during_generation(self):
        self.send.return_value = gemini_response(explanation())
        code, result = self.invoke(self.request(), elapsed=301)
        self.assertEqual((code, result["error"]["code"]), (410, "activity_expired"))
        self.send.assert_called_once()

    def test_only_expired_comparison_removed_after_generation(self):
        request = self.request(durations=(25, 30, 20, 20))
        self.send.return_value = gemini_response(explanation(comparisons=[
            comparison("b"), comparison("d"),
        ]))
        self.assertEqual(self.invoke(request, elapsed=1), (200, expected_detail()))
        self.send.assert_called_once()

    def test_timeout_invalid_steps_truncated_or_unreadable_output(self):
        for upstream in (
            TimeoutError(), gemini_response(explanation(steps=[])),
            gemini_response(explanation(), "MAX_TOKENS"), io.StringIO("bad"),
        ):
            self.send.side_effect = [upstream]
            code, result = self.invoke(self.request())
            self.assertEqual((code, result["error"]["code"]), (503, "detail_unavailable"))

    def test_first_503_recovers_without_repeating_search(self):
        self.send.side_effect = [
            HTTPError("test", 503, "busy", {}, io.BytesIO()), gemini_response(explanation()),
        ]
        with patch.object(api, "sleep"):
            self.assertEqual(self.invoke(self.request()), (200, expected_detail()))
        self.assertEqual(self.send.call_count, 2)

    def test_two_503s_return_retryable_detail_error(self):
        self.send.side_effect = [HTTPError("test", 503, "busy", {}, io.BytesIO()) for _ in range(2)]
        with patch.object(api, "sleep"):
            code, result = self.invoke(self.request())
        self.assertEqual(self.send.call_count, 2)
        self.assertEqual((code, result["error"]["code"]), (503, "detail_unavailable"))
