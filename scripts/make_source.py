"""產生 SideStore / AltStore 來源檔 apps.json。用法：make_source.py <版本> <tag> <IPA 大小 bytes>"""
import json
import sys
from datetime import datetime, timezone

version, tag, size = sys.argv[1], sys.argv[2], int(sys.argv[3])
repo = "LAZYMAOUSE/CardLedger"
raw = f"https://raw.githubusercontent.com/{repo}/main"

source = {
    "name": "刷卡記帳",
    "identifier": "io.github.lazymaouse.cardledger.source",
    "subtitle": "用 iOS 捷徑自動記下刷卡消費",
    "iconURL": f"{raw}/CardLedger/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
    "website": f"https://github.com/{repo}",
    "tintColor": "#1E40AF",
    "apps": [
        {
            "name": "刷卡記帳",
            "bundleIdentifier": "com.example.cardledger",
            "developerName": "LAZYMAOUSE",
            "subtitle": "用 iOS 捷徑自動記下刷卡消費",
            "localizedDescription": "透過捷徑自動化擷取銀行 App 推播、刷卡簡訊與 Apple Pay 交易，自動解析金額、商家、卡片並分類記帳。資料只存在手機本機。",
            "iconURL": f"{raw}/CardLedger/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
            "tintColor": "#1E40AF",
            "category": "utilities",
            "versions": [
                {
                    "version": version,
                    "date": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                    "localizedDescription": f"{tag} 版本",
                    "downloadURL": f"https://github.com/{repo}/releases/download/{tag}/CardLedger-unsigned.ipa",
                    "size": size,
                    "minOSVersion": "17.0",
                }
            ],
            "appPermissions": {"entitlements": [], "privacy": {}},
        }
    ],
    "news": [],
}

with open("apps.json", "w", encoding="utf-8") as f:
    json.dump(source, f, ensure_ascii=False, indent=2)
    f.write("\n")
print(json.dumps(source["apps"][0]["versions"][0], ensure_ascii=False))
