"""Generate native wire whitelists and design constants. No secrets or UI mocks."""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ANDROID = ROOT / "android/app/src/main/java/com/expresshub/app"
IOS = ROOT / "ios/ExpressHub"
OH = ROOT / "harmony/entry/src/main/ets"
HEADER = "// 由 scripts/mobile-contract/generate.py 生成，请在源契约修改。\n"
TOKENS = json.loads((ROOT / "design/tokens/design-tokens.json").read_text())


def write_changed(path, data):
    # A platform branch only contains its native project. Do not create siblings.
    project = path.resolve().relative_to(ROOT).parts[0]
    if project in ("ios", "android", "harmony") and not (ROOT / project).is_dir():
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    if isinstance(data, str):
        data = data.encode("utf-8")
    if not path.exists() or path.read_bytes() != data:
        path.write_bytes(data)


def write(path, lines):
    write_changed(path, HEADER + "\n".join(lines).rstrip() + "\n")


def carrier_labels():
    """The route readiness check and the parser must accept the same labelled number."""
    web = Path(__file__).parent / "web"
    reader = (web / "reader.js").read_text()
    route = web / "route.js"
    target = route.read_text()
    start = "  // BEGIN SHARED CARRIER LABEL"
    end = "  // END SHARED CARRIER LABEL"
    body = reader[reader.index(start):reader.index(end)]
    write_changed(route, target[:target.index(start)] + body + target[target.index(end):])


def flatten(value, key=""):
    if isinstance(value, dict):
        for name, child in value.items():
            yield from flatten(child, key + (name[0].upper() + name[1:] if key else name))
    elif isinstance(value, list):
        for i, child in enumerate(value):
            yield from flatten(child, key + str(i))
    else:
        yield key, value


def argb(color):
    if color.startswith("#"):
        return "FF" + color[1:]
    r, g, b, a = map(float, re.findall(r"[\d.]+", color))
    return f"{round(255*a):02X}{int(r):02X}{int(g):02X}{int(b):02X}"


def constants():
    kt = ["package com.expresshub.app.ui", "", "import androidx.compose.ui.graphics.Color", "",
          "object T {"]
    sw = ["import SwiftUI", "", "enum T {"]
    oh = ["export class T {"]
    for name, color in flatten(TOKENS["color"]):
        v = argb(color)
        kt.append(f"    val {name} = Color(0x{v})")
        a, r, g, b = [int(v[j:j+2], 16) for j in (0, 2, 4, 6)]
        sw.append(f"    static let {name} = Color(.sRGB, red: {r}/255.0, green: {g}/255.0, blue: {b}/255.0, opacity: {a}/255.0)")
        oh.append(f"  static readonly {name}: string = '#{v}'")
    values = {k: TOKENS[k] for k in ("radius", "spacing", "shadow", "motion")}
    values["type"] = TOKENS["typography"]["scale"]
    for name, val in flatten(values):
        if name.endswith("Usage"):
            continue
        kind = "string" if isinstance(val, str) else "number"
        literal = json.dumps(val, ensure_ascii=False)
        kt.append(f"    const val {name} = {literal}" + ("f" if isinstance(val, float) else ""))
        sw.append(f"    static let {name} = {literal}")
        oh.append(f"  static readonly {name}: {kind} = {literal}")
    write(ANDROID / "ui/Tokens.kt", kt + ["}"])
    write(IOS / "UI/Tokens.swift", sw + ["}"])
    write(OH / "common/ui/Tokens.ets", oh + ["}"])


# Only the following properties can enter a sync request. In particular, platform
# credentials, WebKit sessions, local phone masks and track history never do.
def fields(text):
    return {item.split("=")[0]: (item.split("=")[1] if "=" in item else "") for item in text.split()}


snapshot = fields("client_pkg_id tracking_no title location_name phone_tail pickup_code deleted=0")
models = {
    "Account": fields("client_account_id channel remark_name=主号 platform_uid masked_nick phone_tail "
                      "bind_method=web_auto status=bound last_sync_at=? deleted=0"),
    "Parcel": {**snapshot, **fields("channel=manual account_client_id=manual source_type=manual courier "
                                  "shop status_category=transit status_label location_addr code_source=none "
                                  "raw_status latest_trace eta_text is_baseline=0")},
    "Pickup": {**snapshot, **fields("channel account_remark picked_at picked_source=manual time_source=device")},
    "PhoneProfile": fields("phone_tail remark source=auto hidden=0"),
    "Preference": fields("setting_key setting_value"),
    "RunLog": fields("client_log_id account_client_id channel trigger_type=manual result_status=ok "
                     "fail_reason fail_message package_count=0 duration_ms=0"),
}
for k, model in models.items():
    if k != "RunLog":
        model["updated_at"] = "?"


def native_types():
    kt = ["package com.expresshub.app.data", "", "import kotlinx.serialization.Serializable", ""]
    sw = ["import Foundation", ""]
    oh = []
    for model, attributes in models.items():
        kt += ["@Serializable", f"data class {model}("]
        sw += [f"struct {model}: Codable, Equatable, Sendable {{"]
        oh += [f"export class {model} {{"]
        copy = [f"  static clean(row: {model}): {model} {{", f"    const result = new {model}()"]
        for name, default in attributes.items():
            nullable = default == "?"
            is_int = default == "0"
            native = "Int" if is_int else "String?" if nullable else "String"
            literal = "0" if is_int else "null" if nullable else json.dumps(default, ensure_ascii=False)
            kt.append(f"    val {name}: {native} = {literal},")
            sw.append(f"    var {name}: {native}" + ("" if nullable else f" = {literal}"))
            oh_type = "number" if is_int else "string | null" if nullable else "string"
            oh.append(f"  {name}: {oh_type} = {literal}")
            copy.append(f"    result.{name} = row.{name} ?? {literal}")
        kt += [")", ""]
        sw += ["}", ""]
        oh += [""] + copy + ["    return result", "  }", "}", ""]
    write(ANDROID / "data/Records.kt", kt)
    write(IOS / "Core/Models/Records.swift", sw)
    write(OH / "common/data/Records.ets", oh)


def shipment_fields():
    """Canonical wire keys, shared by rendered and raw JSON readers."""
    source = Path(__file__).parent
    spec = json.loads((source / "logistics-fields.json").read_text())
    kt = ["package com.expresshub.app.data", "", "internal object LogisticsFields {"]
    sw = ["import Foundation", "", "enum LogisticsFields {"]
    oh = ["export class LogisticsFields {"]
    js = ["  // BEGIN GENERATED SHIPMENT FIELDS", "  const keys = {"]
    for name, keys in spec.items():
        items = [k.lower().replace("_", "") for k in keys]
        strings = json.dumps(items, ensure_ascii=False)
        kt.append(f"    val {name} = listOf({strings[1:-1]})")
        sw.append(f"    static let {name} = {strings}")
        oh.append(f"  static readonly {name}: string[] = {strings}")
        js.append(f"    {name}: {strings},")
    js.append("  };")
    reader = source / "web/reader.js"
    body = reader.read_text()
    a = body.index("  // BEGIN GENERATED SHIPMENT FIELDS")
    b = body.index("  // END GENERATED SHIPMENT FIELDS")
    write_changed(reader, body[:a] + "\n".join(js) + "\n" + body[b:])
    write(ANDROID / "data/LogisticsFields.kt", kt + ["}"])
    write(IOS / "Core/Models/LogisticsFields.swift", sw + ["}"])
    write(OH / "common/data/LogisticsFields.ets", oh + ["}"])


def patterns():
    rules = json.loads((Path(__file__).parent / "classification.json").read_text())
    kt = ["package com.expresshub.app.data", "", "internal object StatusPatterns {"]
    sw = ["import Foundation", "", "enum StatusPatterns {"]
    oh = ["export class StatusPatterns {"]
    for name, pattern in rules.items():
        value = json.dumps(pattern, ensure_ascii=False)
        kt.append(f"    val {name} = Regex({value})")
        sw.append(f"    static let {name} = {value}")
        oh.append(f"  static readonly {name}: RegExp = /{pattern}/")
    reader = Path(__file__).parent / "web/reader.js"
    body = reader.read_text()
    start = body.index("  // BEGIN GENERATED RECIPIENT PATTERNS")
    end = body.index("  // END GENERATED RECIPIENT PATTERNS")
    js = ["  // BEGIN GENERATED RECIPIENT PATTERNS"]
    for name in ("recipient", "otherContact", "tailLabel"):
        js.append(f"  const {name} = /{rules[name]}/;")
    write_changed(reader, body[:start] + "\n".join(js) + "\n" + body[end:])
    write(ANDROID / "data/StatusPatterns.kt", kt + ["}"])
    write(IOS / "Core/Models/StatusPatterns.swift", sw + ["}"])
    write(OH / "common/data/StatusPatterns.ets", oh + ["}"])


if __name__ == "__main__":
    constants()
    patterns()
    shipment_fields()
    carrier_labels()
    native_types()
    tests = ROOT / "harmony/entry/src/ohosTest/resources/rawfile"
    for vector in (Path(__file__).resolve().parent / "tests").glob("*.json"):
        write_changed(tests / vector.name, vector.read_bytes())
    for resource in (Path(__file__).resolve().parent / "web").glob("*"):
        if resource.suffix in {".js", ".json"}:
            for dest in (ROOT / "android/app/src/main/res/raw", IOS / "Resources",
                         OH.parent / "resources/rawfile"):
                write_changed(dest / resource.name, resource.read_bytes())
