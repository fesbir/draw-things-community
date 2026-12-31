"""Exercise the compiled importer with local SQLite, FlatBuffers and raw NNC tensors."""
import base64
import json
import sqlite3
import struct
import subprocess
import sys
import tempfile
import zlib
import uuid
from pathlib import Path

import flatbuffers


def node(line, time, seed, image, positioned=False, frame=None, edit=1, text_line=0, moods=0, control=None):
    b = flatbuffers.Builder(1024)
    model = b.CreateString("sample.ckpt")
    prompt = b.CreateString("direct")
    clip_text = b.CreateString("cielo 🌙")
    open_text = b.CreateString("saved draft")
    name = b.CreateString("adapter.ckpt")
    refiner = b.CreateString("refiner.ckpt") if seed == 1503 else None
    b.StartObject(3)
    b.PrependUOffsetTRelativeSlot(0, name, 0)
    b.PrependFloat32Slot(1, 0.0625, 0.6)
    if refiner is not None:
        b.PrependInt8Slot(2, 2, 0)
    adapter = b.EndObject()
    b.StartVector(4, 1, 4)
    b.PrependUOffsetTRelative(adapter)
    adapters = b.EndVector()
    if control is not None:
        control_file = b.CreateString("test_control.ckpt")
        blocks = [b.CreateString(x) for x in ("up_blocks.1", "mid_block")]
        b.StartVector(4, len(blocks), 4)
        for block in reversed(blocks):
            b.PrependUOffsetTRelative(block)
        targets = b.EndVector()
        b.StartObject(10)
        b.PrependUOffsetTRelativeSlot(0, control_file, 0)
        b.PrependFloat32Slot(1, 0.625, 1)
        b.PrependFloat32Slot(2, 0.125, 0)
        b.PrependFloat32Slot(3, 0.875, 1)
        b.PrependBoolSlot(4, True, False)
        b.PrependBoolSlot(5, False, True)
        b.PrependFloat32Slot(6, 2, 1)
        b.PrependInt8Slot(7, 2, 0)
        b.PrependUOffsetTRelativeSlot(8, targets, 0)
        b.PrependInt8Slot(9, control, 0)
        network = b.EndObject()
        b.StartVector(4, 1, 4)
        b.PrependUOffsetTRelative(network)
        controls = b.EndVector()
    b.StartObject(123)
    if control is not None:
        b.PrependUOffsetTRelativeSlot(27, controls, 0)
        b.PrependInt64Slot(33, 12345, 0)
    b.PrependInt64Slot(0, line, 0)
    b.PrependInt64Slot(1, time, 0)
    b.PrependUint16Slot(2, 8, 0)
    b.PrependUint16Slot(3, 12, 0)
    b.PrependUint32Slot(4, seed, 0)
    b.PrependUint32Slot(5, 8, 0)
    b.PrependFloat32Slot(6, 1, 0)
    b.PrependFloat32Slot(7, 0.75, 0)
    b.PrependUOffsetTRelativeSlot(8, model, 0)
    b.PrependInt64Slot(9, 0 if line else image, 0)
    b.PrependInt32Slot(40, (2 if positioned else 1) if line else 0, 0)
    if positioned and line:
        b.PrependInt32Slot(42, 32, 0)
        b.PrependInt32Slot(43, 16, 0)
        b.PrependInt32Slot(44, 240, 120)
    b.PrependInt32Slot(58, moods, 0)
    b.PrependInt64Slot(11, 1750000000000000 + seed, 0)
    b.PrependInt64Slot(12, edit, -1)
    b.PrependInt64Slot(13, text_line, -1)
    b.PrependInt8Slot(15, 2, 0)
    b.PrependBoolSlot(23, bool(image), True)
    b.PrependUOffsetTRelativeSlot(30, adapters, 0)
    if refiner is not None:
        b.PrependInt32Slot(91, 2, 5)
        b.PrependInt32Slot(92, 6, -1)
        b.PrependFloat32Slot(93, 0.125, 0.06)
        b.PrependBoolSlot(94, True, False)
        b.PrependInt32Slot(97, 1, 3)
        b.PrependBoolSlot(102, True, False)
        b.PrependInt32Slot(103, 4, 3)
        b.PrependInt32Slot(104, 1, 0)
        b.PrependBoolSlot(115, True, False)
        b.PrependInt32Slot(116, 3, 2)
        b.PrependFloat32Slot(117, 0.75, 0.5)
        b.PrependBoolSlot(83, True, False)
        b.PrependUOffsetTRelativeSlot(84, clip_text, 0)
        b.PrependUOffsetTRelativeSlot(86, open_text, 0)
        b.PrependBoolSlot(95, True, False)
        b.PrependFloat32Slot(37, 0.75, 1)
        b.PrependBoolSlot(38, False, True)
        b.PrependUint32Slot(39, 12, 5)
        b.PrependUint32Slot(60, 192, 127)
        b.PrependFloat32Slot(61, 0.125, 0.02)
        b.PrependFloat32Slot(62, 2.5, 1)
        b.PrependUint32Slot(67, 22, 10)
        b.PrependFloat32Slot(68, 3.25, 1)
        b.PrependFloat32Slot(69, 1.5, 1)
        b.PrependBoolSlot(16, True, False)
        b.PrependUint16Slot(17, 4, 0)
        b.PrependUint16Slot(18, 6, 0)
        b.PrependFloat32Slot(19, 0.625, 0)
        b.PrependUOffsetTRelativeSlot(45, refiner, 0)
        b.PrependFloat32Slot(55, 0.625, 0)
    if line:
        b.PrependUOffsetTRelativeSlot(98, prompt, 0)
    if frame is not None:
        b.PrependInt64Slot(100, 44, -1)
        b.PrependInt32Slot(101, frame, 0)
    b.Finish(b.EndObject())
    return b.Output()


def textnode(start=0, negative_edit=False):
    b = flatbuffers.Builder(256)
    before = b.CreateString("🌙 azul" if negative_edit else "🌙 verde")
    after = b.CreateString("nubes" if negative_edit else "azul")
    negative = b.CreateString("niebla")
    b.StartObject(3)
    b.PrependInt8Slot(0, int(negative_edit), 0)
    b.PrependUOffsetTRelativeSlot(2, after, 0)
    b.Prep(4, 8)
    b.PrependInt32(6 if negative_edit else 5)
    b.PrependInt32(0 if negative_edit else 3)
    b.PrependStructSlot(1, b.Offset(), 0)
    change = b.EndObject()
    b.StartVector(4, 1, 4)
    b.PrependUOffsetTRelative(change)
    changes = b.EndVector()
    b.StartObject(6)
    b.PrependInt64Slot(1, start, 0)
    b.PrependInt64Slot(2, start, 0)
    b.PrependUOffsetTRelativeSlot(3, before, 0)
    b.PrependUOffsetTRelativeSlot(4, negative, 0)
    b.PrependUOffsetTRelativeSlot(5, changes, 0)
    b.Finish(b.EndObject())
    return b.Output()


def position(db, key, value, namespace=""):
    b = flatbuffers.Builder(128)
    name, space = b.CreateString(key), b.CreateString(namespace)
    b.StartObject(11)
    b.PrependUOffsetTRelativeSlot(0, name, 0)
    b.PrependUOffsetTRelativeSlot(1, space, 0)
    b.PrependInt8Slot(3, 1, 0)
    b.PrependInt64Slot(5, value, 0)
    b.Finish(b.EndObject())
    db.execute("INSERT OR REPLACE INTO dictitem_v_dflat_internal__ VALUES(?,?,?)", (key, namespace, b.Output()))


def fixture(source):
    db = sqlite3.connect(source)
    for name in ["tensorhistorynode", "texthistorynode"]:
        db.execute(f"CREATE TABLE {name}(rowid INTEGER PRIMARY KEY AUTOINCREMENT, __pk0 INTEGER, __pk1 INTEGER, p BLOB, UNIQUE(__pk0,__pk1))")
    db.execute("INSERT INTO texthistorynode VALUES(NULL,0,0,?)", (textnode(),))
    for line, time, seed, image in [(0, 0, 1, 0), (0, 1, 2, 0), (1, 1, 1503, 12345)]:
        db.execute("INSERT INTO tensorhistorynode VALUES(NULL,?,?,?)", (line, time, node(line, time, seed, image)))
    db.execute("CREATE TABLE tensors(name TEXT PRIMARY KEY,type INTEGER,format INTEGER,datatype INTEGER,dim BLOB,data BLOB)")
    dim = struct.pack("<12i", 1, 128, 128, 3, *([0] * 8))
    pixels = struct.pack("<eee", 1, 0, -1) * (128 * 128)
    db.execute("INSERT INTO tensors VALUES('tensor_history_12345',1,1,131072,?,?)", (dim, pixels))
    b = flatbuffers.Builder(128)
    b.StartObject(15)
    b.PrependInt64Slot(0, 1, 0)
    b.PrependInt64Slot(1, 1, 0)
    b.PrependInt64Slot(8, 12345, 0)
    b.PrependInt64Slot(9, 98765, 0)
    b.PrependInt64Slot(10, 2468, 0)
    b.PrependInt64Slot(14, 12345, 0)
    b.Finish(b.EndObject())
    db.execute("CREATE TABLE tensordata(__pk0 INTEGER, __pk1 INTEGER, __pk2 INTEGER, p BLOB)")
    db.execute("INSERT INTO tensordata VALUES(1,1,0,?)", (b.Output(),))
    db.execute("INSERT INTO tensors VALUES('custom_12345',1,1,131072,?,?)",
               (dim, struct.pack("<eee", -1, 0, 1) * (128 * 128)))
    depthdim = struct.pack("<12i", 1, 128, 128, 1, *([0] * 8))
    db.execute("INSERT INTO tensors VALUES('depth_map_2468',1,1,131072,?,?)",
               (depthdim, struct.pack("<ee", -1, 1) * (128 * 64)))
    maskdim = struct.pack("<12i", 128, 128, *([0] * 10))
    db.execute("INSERT INTO tensors VALUES('scribble_12345',1,1,4096,?,?)",
               (maskdim, bytes([0, 255]) * (128 * 64)))
    db.execute("INSERT INTO tensors VALUES('binary_mask_98765',1,1,4096,?,?)",
               (maskdim, bytes([2, 3]) * (128 * 64)))
    db.commit()
    db.close()


def place_layers(source, sketch=False, palette=False, mixed=False):
    db = sqlite3.connect(source)
    db.execute("UPDATE tensorhistorynode SET p=? WHERE __pk0=1", (node(1, 1, 1503, 12345, True),))
    db.execute("DELETE FROM tensordata")
    for index, (x, y, width, height) in enumerate([(16, 48, 160, 192), (176, 208, 192, 256)]):
        b = flatbuffers.Builder(256)
        b.StartObject(15)
        b.PrependInt64Slot(0, 1, 0)
        b.PrependInt64Slot(1, 1, 0)
        b.PrependInt64Slot(2, index, 0)
        for slot, value in enumerate([x, y, width, height, 240], start=3):
            b.PrependInt32Slot(slot, value, 0)
        b.PrependInt64Slot(8, 12345 + index, 0)
        b.PrependInt64Slot(9, 98765 + index if mixed else 98765, 0)
        if sketch:
            b.PrependInt64Slot(11, 12345, 0)
        if palette:
            b.PrependInt64Slot(13, 12345, 0)
        b.PrependInt64Slot(14, 12345, 0)
        b.Finish(b.EndObject())
        db.execute("INSERT INTO tensordata VALUES(1,1,?,?)", (index, b.Output()))
    pixels = struct.pack("<eee", -1, 0, 1) * (128 * 128)
    db.execute("INSERT OR REPLACE INTO tensors SELECT 'tensor_history_12346',type,format,datatype,dim,? FROM tensors WHERE name='tensor_history_12345'", (pixels,))
    db.commit()
    db.close()


def add_clip(source):
    # Associate existing stills, deliberately out of database order. No movie encoder.
    db = sqlite3.connect(source)
    db.execute("UPDATE tensorhistorynode SET p=? WHERE __pk0=1", (node(1, 1, 1503, 12345, True, 0),))
    db.execute("UPDATE tensorhistorynode SET p=? WHERE __pk0=0 AND __pk1=1", (node(0, 1, 2, 12346, False, 1),))
    b = flatbuffers.Builder(128)
    b.StartObject(6)
    b.PrependInt64Slot(0, 44, 0)
    b.PrependInt32Slot(1, 2, 0)
    b.PrependFloat64Slot(2, 4.0, 0)
    b.PrependInt32Slot(3, 512, 0)
    b.PrependInt32Slot(4, 768, 0)
    b.PrependInt64Slot(5, 123, 0)
    b.Finish(b.EndObject())
    db.execute("CREATE TABLE clip(__pk0 INTEGER PRIMARY KEY, p BLOB)")
    db.execute("INSERT INTO clip VALUES(44,?)", (b.Output(),))
    dim = struct.pack("<12i", 2, 16000, *([0] * 10))
    samples = bytearray(2 * 16000 * 4)
    struct.pack_into("<f", samples, 0, 0.125)
    struct.pack_into("<f", samples, 4 * (16000 + 9000), -0.25)
    db.execute("INSERT INTO tensors VALUES('audio_123',1,1,16384,?,?)", (dim, samples))
    db.commit()
    db.close()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        source = root / "Studio.sqlite3"
        fixture(source)

        def run(name, ok, source=source):
            before = source.read_bytes()
            target = root / name
            plan = dict(source=source.as_uri(), destination=target.as_uri(), catalog=[])
            result = subprocess.run([sys.argv[1], "--workspace-history"], cwd=root, capture_output=True,
                                    input=json.dumps(plan).encode(), timeout=45)
            assert before == source.read_bytes()
            assert result.returncode == (0 if ok else 1), (result.returncode, result.stdout[:400], result.stderr[:400])
            assert target.exists() == ok
            if ok:
                return json.loads((target / "Project.json").read_text())

        archive = run("Test.vwproject", True)
        entries = {e["flow"]["seed"]: e for e in archive["entries"]}
        assert set(entries) == {1, 2, 1503}
        assert entries[1503]["id"] == archive["active"]
        assert entries[1503]["parent"] == entries[2]["parent"] == entries[1]["id"]
        flow = entries[1503]["flow"]
        assert flow["prompt"] == "direct" and flow["negative"] == "niebla"
        assert entries[1]["flow"]["prompt"] == "🌙 azul"
        assert entries[1]["promptEdits"] == [dict(positive="🌙 verde", negative="niebla")]
        assert all("promptEdits" not in entries[i] for i in (2, 1503))
        assert (flow["width"], flow["height"], flow["steps"], flow["sampler"]) == (512, 768, 8, 2)
        assert flow["adapters"] == {"adapter.ckpt": 0.0625}
        assert flow["adapterModes"]["adapter.ckpt"] == "refiner"
        assert flow["extras"]["refinerModel"] == "refiner.ckpt" and flow["extras"]["refinerStart"] == 0.625
        assert entries[2]["flow"]["adapterModes"]["adapter.ckpt"] == "all"
        for key, expected, fallback in [
            ("teaCacheStart", 2, 5), ("teaCacheEnd", 6, -1), ("teaCacheThreshold", 0.125, 0.06),
            ("teaCache", True, False), ("teaCacheMaxSkipSteps", 1, 3),
            ("causalInference", 4, 0), ("causalInferencePad", 1, 0),
            ("usesSolAttention", True, False), ("solAttentionStart", 3, 2), ("solAttentionTau", 0.75, 0.5),
            ("stage2Steps", 22, 10), ("stage2Guidance", 3.25, 1), ("stage2Shift", 1.5, 1),
            ("clipWeight", 0.75, 1), ("negativePromptForImagePrior", False, True),
            ("imagePriorSteps", 12, 5), ("motionScale", 192, 127),
            ("guidingFrameNoise", 0.125, 0.02), ("startFrameGuidance", 2.5, 1)
        ]:
            assert flow["extras"][key] == expected, key
            assert abs(entries[2]["flow"]["extras"][key] - fallback) < 1e-6, key
        print("Cascade, Kandinsky and SVD history settings and defaults OK")
        assert flow["encoderPrompts"] == {
            "clipL": {"text": "cielo 🌙", "enabled": True},
            "openClipG": {"text": "saved draft", "enabled": False},
            "t5": {"text": "", "enabled": True},
        }
        assert "encoderPrompts" not in entries[2]["flow"]
        print("Separate encoder text, empty override and inactive drafts OK")
        assert flow["extras"]["hiresFix"] and flow["extras"]["hiresFixWidth"] == 256
        assert flow["extras"]["hiresFixHeight"] == 384 and flow["extras"]["hiresFixStrength"] == 0.625
        assert "hiresFixWidth" not in entries[2]["flow"]["extras"]
        assert "refinerModel" not in entries[2]["flow"]["extras"]
        print("Native refiner, start and isolated LoRA stages OK")
        assert flow["image"] == entries[1503]["output"]
        assert archive["format"] == 6 and flow["depthImage"] not in (flow["image"], flow["maskImage"])
        assert "depthImage" not in entries[2]["flow"]
        depth = (root / "Test.vwproject" / flow["depthImage"]).read_bytes()
        assert struct.unpack(">II", depth[16:24]) == (128, 128)
        print("Native depth, mask and image remain independent")
        assert flow["maskImage"] != flow["image"]
        assert (root / "Test.vwproject" / flow["maskImage"]).is_file()
        png = (root / "Test.vwproject" / flow["image"]).read_bytes()
        assert png[:8] == b"\x89PNG\r\n\x1a\n" and struct.unpack(">II", png[16:24]) == (128, 128)
        custom = (root / "Test.vwproject" / flow["controlImage"]).read_bytes()
        assert custom != png and struct.unpack(">II", custom[16:24]) == (128, 128)
        assert "controlImage" not in entries[1]["flow"]
        def replace_mask(pattern):
            with sqlite3.connect(source) as db:
                db.execute("UPDATE tensors SET data=? WHERE name='binary_mask_98765'",
                           (bytes(pattern) * (128 * 128 // len(pattern)),))
        replace_mask([0, 1, 2, 3, 4, 129, 250, 252])
        complex_archive = run("Regions.vwproject", True)
        assert complex_archive["format"] == 11
        native = next(e["flow"] for e in complex_archive["entries"] if e["flow"]["seed"] == 1503)
        assert native["packedMask"]
        raw = (root / "Regions.vwproject" / native["maskImage"]).read_bytes()
        assert raw[24:26] == bytes([8, 0])
        assert struct.unpack(">II", raw[16:24]) == (128, 128)
        database = root / "Snapshot.sqlite3"
        prepared = dict(native, width=128, height=128, prompt="Café 🌙", seed=4294967295)
        prepared["restoreFace"] = True
        prepared["extras"] = dict(prepared["extras"], cropTop=-2, cropLeft=10, originalImageWidth=1024,
            originalImageHeight=768, targetImageWidth=512, targetImageHeight=384, imageGuidanceScale=1.25,
            aestheticScore=6.5, negativeAestheticScore=2.0, negativeOriginalImageWidth=512,
            negativeOriginalImageHeight=320, cfgZeroStar=True, cfgZeroInitSteps=3, colorCalibration="lab",
            compressionArtifacts="jpeg", compressionArtifactsQuality=62.5, snapback=True,
            snapbackPixelDifference=12.5, snapbackBlur=6, snapbackFeather=54, snapbackShadeMatch=False)
        prepared["controls"] = {"control.ckpt": 0.625}
        prepared["controlSettings"] = {"control.ckpt": dict(start=0.125, end=0.75, priority="control",
            input="depth", pooling=True, downsampling=2, blocks="x,y, z", noPrompt=True,
            originalTargets=["x,y", "z"])}
        plan = dict(flow=prepared, png=(root / "Regions.vwproject" / native["image"]).as_uri(),
                    mask=(root / "Regions.vwproject" / native["maskImage"]).as_uri(),
                    destination=database.as_uri())

        def export_snapshot(request, ok):
            result = subprocess.run([sys.argv[1], "--workspace-history-export"], cwd=root, capture_output=True,
                                    input=json.dumps(request).encode(), timeout=45)
            assert result.returncode == (0 if ok else 1), (result.returncode, result.stdout[:400], result.stderr[:400])

        export_snapshot(plan, True)
        original = database.read_bytes()
        assert str(root).encode() not in original and b"/Users/" not in original
        export_snapshot(plan, False)
        assert original == database.read_bytes()
        with sqlite3.connect(database) as check:
            assert check.execute("PRAGMA integrity_check").fetchone() == ("ok",)
            payload, = check.execute("SELECT p FROM tensorhistorynode WHERE __pk0=0 AND __pk1=1").fetchone()
            table = flatbuffers.table.Table(payload, struct.unpack_from("<I", payload)[0])
            assert table.String(table.Pos + table.Offset(4+2*98)).decode() == prepared["prompt"]
            assert table.GetSlot(4+2*4, 0, flatbuffers.number_types.Uint32Flags) == 4294967295
            payload, = check.execute("SELECT p FROM tensordata WHERE __pk0=0 AND __pk1=1 AND __pk2=0").fetchone()
            table = flatbuffers.table.Table(payload, struct.unpack_from("<I", payload)[0])
            ids = [table.GetSlot(4+2*i, 0, flatbuffers.number_types.Int64Flags) for i in (8,9)]
            assert {r[0] for r in check.execute("SELECT name FROM tensors")} == {
                f"tensor_history_{ids[0]}", f"binary_mask_{ids[1]}"}
        check.close()
        recovered = run("Recovered.vwproject", True, database)
        restored = next(e["flow"] for e in recovered["entries"] if e["id"] == recovered["active"])
        for key in ["width","height","prompt","negative","steps","seed","sampler","encoderPrompts",
                    "adapters","adapterModes","checkpoint","controls","controlSettings","restoreFace"]:
            assert restored[key] == prepared[key], key
        for key in prepared["extras"]:
            assert restored["extras"][key] == prepared["extras"][key], key
        assert (root / "Recovered.vwproject" / restored["maskImage"]).read_bytes() == raw
        assert (root / "Recovered.vwproject" / restored["layers"][0]["url"]).read_bytes() == png
        def chunk(kind, data):
            return (struct.pack(">I", len(data)) + kind + data +
                    struct.pack(">I", zlib.crc32(kind + data)))
        alpha = root / "alpha.png"
        pixels = (b"\x00" + bytes([0,0,0,0,255,0,0,255]) * 64) * 128
        alpha.write_bytes(b"\x89PNG\r\n\x1a\n" +
                          chunk(b"IHDR", struct.pack(">IIBBBBB",128,128,8,6,0,0,0)) +
                          chunk(b"IDAT", zlib.compress(pixels)) + chunk(b"IEND", b""))
        alpha_db = root / "Alpha.sqlite3"
        export_snapshot(dict(plan, png=alpha.as_uri(), destination=alpha_db.as_uri()), True)
        alpha_copy = run("Alpha.vwproject", True, alpha_db)
        alpha_flow = next(e["flow"] for e in alpha_copy["entries"] if e["id"] == alpha_copy["active"])
        rgba = (root / "Alpha.vwproject" / alpha_flow["layers"][0]["url"]).read_bytes()
        assert rgba[24:26] == bytes([8,6])
        compressed = bytearray()
        pos = 8
        while pos < len(rgba):
            length, kind = struct.unpack_from(">I4s", rgba, pos)
            if kind == b"IDAT":
                compressed.extend(rgba[pos+8:pos+8+length])
            pos += 12 + length
        first_row = zlib.decompress(compressed)
        # The first sample on the first row has no predictors for any PNG filter.
        assert first_row[4] == 0 and first_row[8] == 255
        print("Snapshot keeps transparent and opaque pixels OK")
        plane_db = root / "Planes.sqlite3"
        def plane(name, bounds, source, original, **settings):
            info = dict(image=0, original=0, base=False, opacity=1, name=name, bounds=bounds)
            info.update(settings)
            return dict(png=source,original=original,info=info)
        whole = [[0,0],[128,128]]
        primary = plane("Base",whole,plan["png"],plan["png"],base=True)
        upper = plane("Giro 🌙",whole,alpha.as_uri(),plan["png"],angle=27.5,scale=0.625,
                      opacity=0.5,x=-0.125,y=0.25)
        corner = plane("Detalle",[[32,-16],[64,96]],alpha.as_uri(),alpha.as_uri(),
                       x=0,y=-0.25,extent=[0.5,0.75])
        planes = dict(flow=prepared,mask=plan["mask"],planes=[primary,upper,corner],destination=plane_db.as_uri())
        export_snapshot(planes,True)
        with sqlite3.connect(plane_db) as check:
            rows = check.execute("SELECT __pk2,p FROM tensordata ORDER BY __pk2").fetchall()
            assert [r[0] for r in rows] == [0,1,2]
            for i, payload in rows:
                table = flatbuffers.table.Table(payload,struct.unpack_from("<I",payload)[0])
                coords = [table.GetSlot(4+2*n,0,flatbuffers.number_types.Int32Flags) for n in range(3,8)]
                assert coords == ([32,-16,64,96,120] if i==2 else [0,0,128,128,120])
                assert (table.GetSlot(22,0,flatbuffers.number_types.Int64Flags) > 0) == (i==0)
            assert check.execute("SELECT count(*) FROM tensors").fetchone() == (3,)
        check.close()
        assert str(root).encode() not in plane_db.read_bytes()
        result = run("Planes.vwproject",True,plane_db)
        layered = next(e["flow"] for e in result["entries"] if e["id"] == result["active"])
        assert layered["packedMask"] and [l["name"] for l in layered["layers"]] == ["Giro 🌙","Detalle"]
        editable = layered["layers"][0]
        assert editable["url"] == layered["image"]
        for prop in ["x","y","scale","opacity","angle"]:
            assert editable[prop] == upper["info"][prop]
        assert layered["layers"][1]["nativeExtent"] == [0.5,0.75]
        with sqlite3.connect(plane_db) as check:
            check.execute("DELETE FROM dictitem_v_dflat_internal__ WHERE __pk1='video_workspace_layer'")
        check.close()
        fallback = run("Standard.vwproject",True,plane_db)
        plain = next(e["flow"] for e in fallback["entries"] if e["id"] == fallback["active"])
        assert len(plain["layers"]) == 3 and plain["layers"][2]["y"] == -0.25
        assert plain["layers"][0]["url"] != plain["layers"][1]["url"] == plain["layers"][2]["url"]
        partial = root / "Partial.sqlite3"
        export_snapshot(dict(planes,planes=[corner],destination=partial.as_uri()),True)
        with sqlite3.connect(partial) as check:
            assert check.execute("SELECT count(*) FROM tensordata").fetchone() == (2,)
        check.close()
        moved = run("Partial.vwproject",True,partial)
        current = next(e["flow"] for e in moved["entries"] if e["id"] == moved["active"])
        assert (root / "Partial.vwproject" / current["maskImage"]).read_bytes() == raw
        bad_db = root / "InvalidLayer.sqlite3"
        bad = dict(upper,info=dict(upper["info"],bounds=[[1.5,0],[128,128]]))
        export_snapshot(dict(planes,planes=[bad],destination=bad_db.as_uri()),False)
        assert not bad_db.exists()
        paint = dict(upper,info=dict(upper["info"],paint=True,name="Trazos"))
        stroke = dict(points=[[0.25,0.5],[0.2,0.7]],width=0.25,red=0.1,green=0.6,blue=0.8,
                      erase=False,mask=False)
        ink = [stroke,dict(stroke,mask=True),dict(stroke,erase=True)]
        brush = dict(prepared,strokes=ink,maskImage=None,packedMask=None,paintPlane=dict(visible=True,opacity=0.5))
        brushes = root / "Brushes.sqlite3"
        export_snapshot(dict(planes,flow=brush,planes=[primary,paint],destination=brushes.as_uri()),True)
        painted = run("Brushes.vwproject",True,brushes)
        current = next(e["flow"] for e in painted["entries"] if e["id"] == painted["active"])
        assert current["strokes"] == ink and current["paintPlane"]["opacity"] == 0.5
        assert "maskImage" not in current and "layers" not in current
        clipped = root / "Clipped.sqlite3"
        secret = (root / "private-selection.png").as_uri()
        limited = dict(brush,strokes=[dict(stroke,clip=secret),ink[1]])
        export_snapshot(dict(planes,flow=limited,planes=[primary,paint],destination=clipped.as_uri()),True)
        assert b"private-selection" not in clipped.read_bytes()
        painted = run("Clipped.vwproject",True,clipped)
        current = next(e["flow"] for e in painted["entries"] if e["id"] == painted["active"])
        assert current["strokes"] == [ink[1]] and current["layers"][0]["name"] == "Trazos"
        print("Editable brush, mask, eraser and clipped raster fallback OK")
        print("Editable layer order, independent mask, native fallback and transforms OK")
        blank = root / "Empty.sqlite3"
        export_snapshot(dict(flow=prepared,destination=blank.as_uri()), True)
        reopened = run("Empty.vwproject", True, blank)
        assert len(reopened["entries"]) == 1 and reopened["entries"][0]["flow"]["prompt"] == prepared["prompt"]
        # The parent of side-B2 must remain side-B, not the higher lineage at depth 1.
        db_path = root / "Branches.sqlite3"
        ids = [str(uuid.uuid4()).upper() for _ in range(7)]
        parents = [None,0,1,0,3,3,5]
        texts = [dict(positive=f"🌙 revisión {i}",negative="noche") for i in range(66)]
        def version(i):
            canvas = dict(plan,flow=dict(prepared,seed=i+100,prompt=f"Rama {i}"))
            if i == 0:
                canvas.pop("png")
                canvas.pop("mask")
            return dict(id=ids[i],parent=ids[parents[i]] if i else None,date=800000000+i,
                        generated=i == 6,action=["Lienzo borrado","Pincel","Máscara","Boceto","Profundidad","Guardado","Generación"][i],
                        edits=texts[:52] if i==3 else None,canvas=canvas)
        frames = [version(i) for i in [6,5,4,3,2,1,0]]
        history = dict(flow=prepared,frames=frames,destination=db_path.as_uri(),
                       active=ids[1],head=ids[2],editor=dict(items=texts,index=49))
        export_snapshot(history, True)
        with sqlite3.connect(db_path) as check:
            assert check.execute("PRAGMA integrity_check").fetchone() == ("ok",)
            assert check.execute("SELECT count(*) FROM tensorhistorynode").fetchone() == (7,)
            assert check.execute("SELECT count(*) FROM tensordata").fetchone() == (6,)
            assert check.execute("SELECT count(*) FROM tensors").fetchone() == (2,)
            assert check.execute("SELECT __pk1 FROM tensorhistorynode ORDER BY __pk0 DESC, __pk1 DESC LIMIT 1").fetchone() == (2,)
            assert check.execute("SELECT count(*) FROM texthistorynode WHERE __pk0=7").fetchone() == (2,)
        check.close()
        result = run("Branches.vwproject", True, db_path)
        nodes = {e["flow"]["seed"]-100:e for e in result["entries"]}
        assert len(nodes)==7 and result["active"]==nodes[1]["id"] and result["head"]==nodes[2]["id"]
        for i, parent in enumerate(parents):
            assert nodes[i].get("parent") == (nodes[parent]["id"] if i else None)
            assert nodes[i]["date"] == 800000000+i
            assert ("output" in nodes[i]) == (i==6)
            assert nodes[i]["action"] == ["Lienzo borrado","Pincel","Máscara","Boceto","Profundidad","Edición","Generación"][i]
        assert result["editor"] == history["editor"]
        assert nodes[3]["promptEdits"][:52] == texts[:52]
        invalid = root / "Invalid.sqlite3"
        export_snapshot(dict(history,head=ids[6],destination=invalid.as_uri()), False)
        assert not invalid.exists()
        export_snapshot(dict(history,frames=frames+[frames[0]],destination=invalid.as_uri()), False)
        assert not invalid.exists()
        export_snapshot(dict(history,frames=frames[:-1]+[dict(frames[-1],parent=ids[6])],
                             destination=invalid.as_uri()), False)
        assert not invalid.exists()
        larger = root / "Double.png"
        pixels = (b"\x00" + bytes([255,0,0]) * 256) * 256
        larger.write_bytes(b"\x89PNG\r\n\x1a\n" +
                           chunk(b"IHDR", struct.pack(">IIBBBBB",256,256,8,2,0,0,0)) +
                           chunk(b"IDAT", zlib.compress(pixels)) + chunk(b"IEND", b""))
        double_db = root / "Double.sqlite3"
        frame = dict(frames[0],parent=None,canvas=dict(plan,png=larger.as_uri()))
        export_snapshot(dict(flow=prepared,frames=[frame],active=ids[6],destination=double_db.as_uri()),True)
        double = run("Double.vwproject",True,double_db)["entries"][0]
        full = root / "Double.vwproject" / double["flow"]["layers"][0]["url"]
        assert struct.unpack(">II",full.read_bytes()[16:24]) == (256,256)
        assert double["flow"]["width"] == 128 and double["output"] == full.name
        print("Full-resolution source tensor retained for upscaled results OK")
        print("Nested SQLite branches, generated results, editor segment and cursor round trip OK")
        print("SQLite snapshot, Unicode, parameters, tensors, mask and collision OK")
        with sqlite3.connect(source) as db:
            db.execute("INSERT INTO tensors SELECT 'binary_mask_98766', type, format, datatype, dim, ? "
                       "FROM tensors WHERE name='binary_mask_98765'", (bytes([2, 3]) * (128 * 64),))
        place_layers(source, mixed=True)
        moved = run("MixedRegions.vwproject", True)
        native = next(e["flow"] for e in moved["entries"] if e["flow"]["seed"] == 1503)
        assert native["packedMask"]
        raw = (root / "MixedRegions.vwproject" / native["maskImage"]).read_bytes()
        assert struct.unpack(">II", raw[16:24]) == (512, 768)
        replace_mask([2, 3])
        print("Native packed masks and positioned regions OK")
        place_layers(source)
        positioned = run("Layers.vwproject", True)
        assert positioned["format"] == 3
        entry = next(e for e in positioned["entries"] if e["id"] == positioned["active"])
        layers = entry["flow"]["layers"]
        assert len(layers) == 2 and layers[0]["nativeExtent"] == [0.3125, 0.25]
        assert [item["name"] for item in layers] == ["Capa 1", "Capa 2"]
        assert layers[0]["x"] == -0.40625 and layers[1]["x"] == 0.25
        assert entry["output"] not in [layer["url"] for layer in layers]
        for filename in [entry["output"], entry["flow"]["maskImage"], entry["flow"]["controlImage"]]:
            data = (root / "Layers.vwproject" / filename).read_bytes()
            assert struct.unpack(">II", data[16:24]) == (512, 768)
        place_layers(source, sketch=True)
        sketches = run("Sketch.vwproject", True)
        assert sketches["format"] == 8
        current = next(e["flow"] for e in sketches["entries"] if e["flow"]["seed"] == 1503)
        sketch = current["sketch"]
        assert sketch["enabled"] and sketch["image"] != current["maskImage"]
        data = (root / "Sketch.vwproject" / sketch["image"]).read_bytes()
        assert struct.unpack(">II", data[16:24]) == (512, 768)
        assert all("sketch" not in e["flow"] for e in sketches["entries"] if e["flow"]["seed"] != 1503)
        print("Positioned native sketches and isolated branches OK")
        db = sqlite3.connect(source)
        dims = struct.pack("<12i", 1, 2, 2, 3, *([0]*8))
        db.execute("INSERT INTO tensors VALUES('color_palette_12345',1,1,131072,?,?)",
                   (dims, struct.pack("<eee", 1,-1,-1)*4))
        db.commit()
        db.close()
        place_layers(source, palette=True)
        colors = run("Palette.vwproject", True)
        assert colors["format"] == 9
        active = next(e["flow"] for e in colors["entries"] if e["flow"]["seed"] == 1503)
        grid = active["palette"]
        assert grid["enabled"] and (grid["columns"],grid["rows"]) == (8,12)
        rgb = base64.b64decode(grid["rgb"])
        assert len(rgb) == 8*12*3 and rgb[24:27] == bytes([255,0,0])
        assert rgb[-3:] == bytes([255,255,255])
        assert all("palette" not in e["flow"] for e in colors["entries"] if e["flow"]["seed"] != 1503)
        print("Native color palette placement, size and isolated branches OK")
        place_layers(source)
        add_clip(source)
        grouped = run("Clip.vwproject", True)
        assert grouped["format"] == 4
        clips = {e["flow"]["seed"]: e["clip"] for e in grouped["entries"] if "clip" in e}
        assert clips[2]["index"] == 1 and clips[1503]["index"] == 0
        assert clips[2]["group"] == clips[1503]["group"] and clips[2]["count"] == 2
        assert clips[2]["fps"] == 4 and clips[2]["audio"] == clips[1503]["audio"]
        wav = (root / "Clip.vwproject" / clips[2]["audio"]).read_bytes()
        assert wav[:4] == b"RIFF" and wav[8:12] == b"WAVE"
        fmt = wav.index(b"fmt ") + 8
        assert struct.unpack_from("<HI", wav, fmt + 2) == (2, 32000)
        offset = wav.index(b"data") + 8
        assert struct.unpack_from("<ff", wav, offset) == (0.125, 0)
        assert struct.unpack_from("<ff", wav, offset + 8 * 9000) == (0, -0.25)
        assert not any(e["flow"].get("audio") for e in grouped["entries"])
        print("Native clip indices, fractional duration, stereo WAV and isolated output audio OK")
        exported = root / "ClipHistory.sqlite3"
        sound = (root / "Clip.vwproject" / clips[2]["audio"]).as_uri()

        def member(seed, index):
            clip = dict(clips[seed], audio=sound, fps=24000/1001)
            return dict(id=ids[index], parent=ids[0] if index else None, date=800000000+index,
                        generated=True, clip=clip, canvas=dict(plan, flow=dict(prepared, seed=seed)))

        one, zero = member(2, 1), member(1503, 0)
        bundle = dict(flow=prepared, frames=[one, zero], active=zero["id"], head=one["id"],
                      destination=exported.as_uri())
        export_snapshot(bundle, True)
        copied = run("ClipCopy.vwproject", True, exported)
        pair = {e["flow"]["seed"]: e["clip"] for e in copied["entries"] if "clip" in e}
        assert pair[2]["index"] == 1 and pair[1503]["index"] == 0
        assert pair[2]["fps"] == 24000/1001 and pair[2]["audio"] == pair[1503]["audio"]
        pcm = (root / "ClipCopy.vwproject" / pair[2]["audio"]).read_bytes()
        assert struct.unpack_from("<HI", pcm, pcm.index(b"fmt ") + 10) == (2, 32000)
        start = pcm.index(b"data") + 8
        assert pcm[start:start+16000*8] == wav[offset:offset+16000*8]
        silent = root / "Silent.sqlite3"
        export_snapshot(dict(bundle, destination=silent.as_uri(), frames=[
            dict(frame, clip=dict(frame["clip"], audio=None)) for frame in (one, zero)]), True)
        muted = run("Silent.vwproject", True, silent)
        assert sum("clip" in e for e in muted["entries"]) == 2
        assert all(not e.get("clip", {}).get("audio") for e in muted["entries"])
        invalid = root / "BadClip.sqlite3"
        for change in [dict(index=0), dict(count=3), dict(audio=None), dict(fps=0), dict(fps=25)]:
            bad = dict(one, clip=dict(one["clip"], **change))
            export_snapshot(dict(bundle, destination=invalid.as_uri(), frames=[bad, zero]), False)
            assert not invalid.exists()
        print("SQLite clip export, fractional fps, exact stereo PCM, silent and malformed groups OK")
        db = sqlite3.connect(source)
        db.execute("CREATE TABLE dictitem_v_dflat_internal__(__pk0 TEXT, __pk1 TEXT, p BLOB, UNIQUE(__pk0,__pk1))")
        position(db, "image_seek_to", 0)
        position(db, "image_seek_to", 1, "other")
        position(db, "text_seek_to", 1)
        db.execute("INSERT INTO texthistorynode VALUES(NULL,0,1,?)", (textnode(1, True),))
        db.execute("UPDATE tensorhistorynode SET p=? WHERE __pk0=0 AND __pk1=0", (node(0,0,1,0,edit=2),))
        db.commit()
        restored = run("Seek.vwproject", True)
        by_seed = {entry["flow"]["seed"]: entry for entry in restored["entries"]}
        assert restored["active"] == by_seed[1]["id"] and restored["head"] == by_seed[1503]["id"]
        assert [x["positive"] for x in by_seed[1]["promptEdits"]] == ["🌙 verde", "🌙 azul"]
        assert by_seed[1]["flow"]["negative"] == "nubes"
        assert restored["editor"]["index"] == 1
        assert [x["negative"] for x in restored["editor"]["items"]] == ["niebla","niebla","nubes"]
        position(db, "image_seek_to", 1)
        position(db, "image_seek_to_lineage", 0)
        position(db, "text_seek_to", 999)
        db.commit()
        older = run("Older.vwproject", True)
        assert next(e for e in older["entries"] if e["id"] == older["active"])["flow"]["seed"] == 2
        assert older["editor"]["index"] == 2
        position(db, "image_seek_to", 0)
        db.commit()
        shared = run("SharedRoot.vwproject", True)
        shared_rows = {e["flow"]["seed"]: e for e in shared["entries"]}
        assert shared["active"] == shared_rows[1]["id"] and shared["head"] == shared_rows[1503]["id"]
        db.execute("DELETE FROM tensorhistorynode WHERE __pk0=0 AND __pk1=0")
        db.commit()
        without_root = run("ImplicitRoot.vwproject", True)
        root_row = next(e for e in without_root["entries"] if e.get("initial"))
        assert root_row["id"] == without_root["active"]
        assert root_row["flow"]["checkpoint"]["kind"] == "disabled"
        assert not root_row.get("output") and not root_row.get("parent")
        assert all(e["parent"] == root_row["id"] for e in without_root["entries"] if not e.get("initial"))
        assert next(e for e in without_root["entries"] if e["id"] == without_root["head"])["flow"]["seed"] == 1503
        db.execute("INSERT INTO tensorhistorynode VALUES(NULL,0,0,?)", (node(0,0,1,0,edit=2),))
        print("Explicit shared ancestor and implicit empty canvas cursor OK")
        db.execute("DELETE FROM dictitem_v_dflat_internal__")
        db.execute("DELETE FROM texthistorynode WHERE __pk1=1")
        db.commit()
        db.close()
        print("Saved image and text cursors, branch selection, namespace and mixed segments OK")
        db = sqlite3.connect(source)
        db.execute("UPDATE tensorhistorynode SET p=? WHERE __pk0=0 AND __pk1=0", (node(0,0,1,0,moods=2),))
        db.execute("CREATE TABLE tensormoodboarddata(__pk0 INTEGER, __pk1 INTEGER, __pk2 INTEGER, p BLOB)")
        for index, weight in [(1,1.25), (0,0.625)]:
            builder = flatbuffers.Builder(128)
            builder.StartObject(5)
            builder.PrependInt64Slot(2,index,0)
            builder.PrependInt64Slot(3,12345,0)
            builder.PrependFloat32Slot(4,weight,0)
            builder.Finish(builder.EndObject())
            db.execute("INSERT INTO tensormoodboarddata VALUES(0,0,?,?)", (index,builder.Output()))
        db.execute("INSERT INTO tensors SELECT 'shuffle_12345',type,format,datatype,dim,data FROM tensors WHERE name='tensor_history_12345'")
        db.commit()
        db.close()
        board = run("Board.vwproject", True)
        assert board["format"] == 5
        base = next(e["flow"] for e in board["entries"] if e["flow"]["seed"] == 1)
        assert not base.get("image") and not base.get("layers")
        assert [item["weight"] for item in base["moodboard"]] == [0.625,1.25]
        names = {item["url"] for item in base["moodboard"]}
        assert len(names) == 1 and (root / "Board.vwproject" / names.pop()).is_file()
        assert all(not e["flow"].get("moodboard") for e in board["entries"] if e["flow"]["seed"] != 1)
        print("Native moodboard order, weights, shared tensor and lineage OK")
        for code in (10, 99):
            db = sqlite3.connect(source)
            db.execute("UPDATE tensorhistorynode SET p=? WHERE __pk0=0 AND __pk1=0",
                       (node(0,0,1,0,control=code),))
            db.commit()
            db.close()
            name = f"Control{code}.vwproject"
            imported = run(name, code == 10)
            if code != 10:
                continue
            base = next(e["flow"] for e in imported["entries"] if e["flow"]["seed"] == 1)
            assert base["controls"] == {"test_control.ckpt": 0.625}
            options = base["controlSettings"]["test_control.ckpt"]
            assert options["input"] == "segmentation" and options["priority"] == "control"
            assert options["noPrompt"] and not options["pooling"] and options["downsampling"] == 2
            assert options["start"] == 0.125 and options["end"] == 0.875
            assert options["originalTargets"] == ["up_blocks.1", "mid_block"]
            assert options["blocks"] == "up_blocks.1, mid_block"
            assert (root / name / base["controlImage"]).read_bytes() == custom
            assert not base.get("image") and not base.get("layers")
        print("Native custom control, placement, input override, ordered targets and invalid code OK")
        db = sqlite3.connect(source)
        db.execute("UPDATE tensorhistorynode SET p=? WHERE __pk0=0 AND __pk1=0", (node(0,0,1,0),))
        db.commit()
        db.close()
        wal = root / "Studio.sqlite3-wal"
        wal.touch()
        run("Active", False)
        wal.unlink()
        db = sqlite3.connect(source)
        db.execute("UPDATE tensorhistorynode SET p = x'ffff'")
        db.commit()
        db.close()
        run("Broken", False)
        db = sqlite3.connect(source)
        db.execute("DELETE FROM tensorhistorynode")
        db.execute("INSERT INTO texthistorynode VALUES(NULL,0,1,?)", (textnode(1, True),))
        db.commit()
        db.close()
        only = run("Text.vwproject", True)["entries"]
        assert len(only) == 1
        assert only[0]["flow"]["prompt"] == "🌙 azul" and only[0]["flow"]["negative"] == "nubes"
        assert only[0]["promptEdits"] == [
            dict(positive="🌙 verde", negative="niebla"),
            dict(positive="🌙 azul", negative="niebla"),
        ]
        print("Native positive and negative text segments OK")
        print("SQLite import, branches, UTF-16, prompts, settings, LoRA, tensor PNG, WAL and corruption checks OK")
