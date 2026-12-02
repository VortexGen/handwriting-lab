#!/usr/bin/env python3
"""CPU reference. Install numpy, pillow, onnx, onnxruntime and tokenizers."""
import argparse
import hashlib
import json
from pathlib import Path
import resource
import time
import traceback

import numpy as np
import onnx
import onnxruntime as ort
from PIL import Image, ImageOps
from tokenizers import Tokenizer


def inspect(path):
    graph = onnx.load(path, load_external_data=False)
    def tensors(values):
        return {value.name: onnx.helper.printable_type(value.type) for value in values}
    with path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    return {
        "file": path.name, "bytes": path.stat().st_size, "sha256": digest,
        "onnx": onnx.__version__, "ir": graph.ir_version,
        "opsets": {item.domain or "ai.onnx": item.version for item in graph.opset_import},
        "producer": graph.producer_name, "producer_version": graph.producer_version,
        "inputs": tensors(graph.graph.input), "outputs": tensors(graph.graph.output),
        "control_flow": [
            {"name": node.name, "op": node.op_type,
             "inputs": list(node.input), "outputs": list(node.output)}
            for node in graph.graph.node if node.op_type in {"If", "Loop", "Scan"}
        ],
    }


def pp_official(image):
    """PaddleX UniMERNetImgDecode + test transform for grayscale ink."""
    image = image.convert("L")
    pixels = np.asarray(image)
    low, high = int(pixels.min()), int(pixels.max())
    if high > low:
        y, x = np.where((pixels.astype(float) - low) * (255 / (high - low)) < 200)
        image = image.crop((x.min(), y.min(), x.max() + 1, y.max() + 1))
    width, height = image.size
    size = (max(384, int(384 * width / height)), max(384, int(384 * height / width)))
    image = image.resize(size, Image.Resampling.BILINEAR)
    image.thumbnail((384, 384), Image.Resampling.BICUBIC)
    dx, dy = 384 - image.width, 384 - image.height
    image = ImageOps.expand(image, (dx // 2, dy // 2, dx - dx // 2, dy - dy // 2))
    return image, ((np.asarray(image, dtype=np.float32) / 255 - .7931) / .1738)[None, None]


def trocr_tensor(image, config):
    image = image.convert("RGB").resize(
        (config["size"]["width"], config["size"]["height"]), config["resample"]
    )
    pixels = np.asarray(image, dtype=np.float64) * config["rescale_factor"]
    mean = np.asarray(config["image_mean"], dtype=np.float32)
    std = np.asarray(config["image_std"], dtype=np.float32)
    tensor = ((pixels.astype(np.float32) - mean) / std).transpose(2, 0, 1)
    return image, tensor[None].copy()


def stats(tensor):
    hist, edges = np.histogram(tensor, bins=32)
    return dict(shape=list(tensor.shape), dtype=str(tensor.dtype),
                min=float(tensor.min()), max=float(tensor.max()),
                mean=float(tensor.mean()), std=float(tensor.std()),
                histogram=hist.tolist(), bin_edges=edges.tolist())


def ms(start):
    return (time.perf_counter() - start) * 1000


def session(path, threads):
    options = ort.SessionOptions()
    options.intra_op_num_threads = threads
    return ort.InferenceSession(str(path), options, providers=["CPUExecutionProvider"])


def tr_ocr(args, image, output, report):
    bundle = args.bundle
    config = json.loads((bundle / "preprocessor_config.json").read_text())
    generation = json.loads((bundle / "generation_config.json").read_text())
    encoder_path, decoder_path = (bundle / f"{name}_model.onnx" for name in ("encoder", "decoder"))
    report["models"] = [inspect(encoder_path), inspect(decoder_path)]
    start = time.perf_counter()
    encoder, decoder = session(encoder_path, args.threads), session(decoder_path, args.threads)
    tokenizer_path = bundle / "tokenizer.json"
    tokenizer = Tokenizer.from_file(str(tokenizer_path))
    report["tokenizer_sha256"] = hashlib.sha256(tokenizer_path.read_bytes()).hexdigest()
    report["load_ms"] = ms(start)
    report["runs"] = []
    for index in range(args.repeats):
        total = time.perf_counter()
        start = time.perf_counter()
        processed, tensor = trocr_tensor(image, config)
        preprocessing_ms = ms(start)
        start = time.perf_counter()
        hidden, = encoder.run(["last_hidden_state"], {"pixel_values": tensor})
        encoder_ms = ms(start)
        ids = [generation["decoder_start_token_id"]]
        start = time.perf_counter()
        for _ in range(args.max_tokens):
            logits, = decoder.run(["logits"], {
                "input_ids": np.array([ids], dtype=np.int64),
                "encoder_hidden_states": hidden,
            })
            ids.append(int(np.argmax(logits[0, -1, :])))
            if ids[-1] == generation["eos_token_id"]:
                break
        decoder_ms = ms(start)
        start = time.perf_counter()
        eos = ids[-1] == generation["eos_token_id"] and len(ids) > 1
        text = tokenizer.decode(ids[1:-1]) if eos else None
        detokenization_ms = ms(start)
        report["runs"].append(dict(
            run=index + 1, tokens=ids, text=text, eos=eos,
            preprocessing_ms=preprocessing_ms, encoder_ms=encoder_ms,
            decoder_ms=decoder_ms, detokenization_ms=detokenization_ms,
            total_ms=ms(total),
        ))
        if index == 0:
            np.save(output / "encoder.npy", hidden)
            report["encoder_output"] = stats(hidden)
    return processed, tensor


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", choices=["trocr", "pp-official-preprocess", "pp-onnx"])
    parser.add_argument("image", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--bundle", type=Path)
    parser.add_argument("--threads", type=int, default=2)
    parser.add_argument("--repeats", type=int, default=3)
    parser.add_argument("--max-tokens", type=int, default=128)
    parser.add_argument("--tensor", type=Path, help="Compare a Flutter little-endian float32 tensor")
    parser.add_argument("--feed-tensor", type=Path,
                        help="Feed a legacy Flutter little-endian float32 tensor to pp-onnx")
    args = parser.parse_args()
    if args.feed_tensor and args.model != "pp-onnx":
        parser.error("--feed-tensor is only for pp-onnx")
    if min(args.repeats, args.max_tokens, args.threads) < 1:
        parser.error("threads, repeats and max-tokens must be positive")
    if args.model != "pp-official-preprocess" and not args.bundle:
        parser.error("--bundle is required for inference")
    args.output.mkdir(parents=True, exist_ok=False)
    image = Image.open(args.image)
    report = {"runtime": ort.__version__, "backend": "CPUExecutionProvider",
              "profile": args.model, "threads": args.threads,
              "image_sha256": hashlib.sha256(args.image.read_bytes()).hexdigest()}
    try:
        if args.model == "trocr":
            processed, tensor = tr_ocr(args, image, args.output, report)
        else:
            processed, tensor = pp_official(image)
        processed.save(args.output / "processed.png")
        np.save(args.output / "input.npy", tensor)
        report["input"] = stats(tensor)
        if args.tensor:
            flutter = np.fromfile(args.tensor, dtype="<f4").reshape(tensor.shape)
            error = np.abs(tensor - flutter)
            report["parity"] = {"flutter": stats(flutter), "max_abs": float(error.max()),
                                "mean_abs": float(error.mean())}
        if args.model == "pp-onnx":
            path = args.bundle / "model.onnx"
            report["models"] = [inspect(path)]
            runtime = session(path, args.threads)
            if args.feed_tensor:
                tensor = np.fromfile(args.feed_tensor, dtype="<f4").reshape(tensor.shape)
                report["fed_tensor"] = stats(tensor)
                np.save(args.output / "fed_tensor.npy", tensor)
            input_name, = [item.name for item in runtime.get_inputs()]
            report["runs"] = []
            for _ in range(args.repeats):
                start = time.perf_counter()
                outputs = runtime.run(None, {input_name: tensor})
                report["runs"].append({"outputs": [value.tolist() for value in outputs],
                                       "latency_ms": ms(start)})
    except Exception:
        report["error"] = traceback.format_exc()
        raise
    finally:
        report["host_peak_rss_kib_linux"] = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
        (args.output / "report.json").write_text(json.dumps(report, indent=2) + "\n")


if __name__ == "__main__":
    main()
