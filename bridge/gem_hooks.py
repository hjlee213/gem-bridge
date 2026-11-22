"""LiteLLM proxy hook for the gem bridge.

1. Claude Code sends its own thinking/effort fields (`thinking`, `output_config.effort`).
   LiteLLM maps some of them onto Gemini's thinkingLevel and they override the deployment's
   `reasoning_effort`, so the level would depend on what the CLI happens to send.
   Strip them so the model name alone (e.g. gemini-4-neon-high) decides the thinking level.
2. Claude Code marks prompt blocks with `cache_control`. LiteLLM turns those into Gemini
   explicit context caching, which Gemini 4 rejects ("Explicit caching is not supported").
   Strip the markers; Gemini 4's implicit caching still applies automatically.
"""

from litellm.integrations.custom_logger import CustomLogger

_STRIP = ("thinking", "output_config", "reasoning_effort")


def _drop_cache_control(obj):
    if isinstance(obj, dict):
        obj.pop("cache_control", None)
        for value in obj.values():
            _drop_cache_control(value)
    elif isinstance(obj, list):
        for item in obj:
            _drop_cache_control(item)


class GemBridgeHooks(CustomLogger):
    async def async_pre_call_hook(self, user_api_key_dict, cache, data, call_type):
        if str(data.get("model", "")).startswith("gemini-"):
            for key in _STRIP:
                data.pop(key, None)
            for key in ("system", "messages", "tools"):
                _drop_cache_control(data.get(key))
        return data


proxy_handler_instance = GemBridgeHooks()
