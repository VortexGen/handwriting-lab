#!/usr/bin/env python3
"""Run the verified Paddle checkpoint on the same NPY tensor as ONNX Runtime."""
import argparse
import hashlib
import json
from pathlib import Path
import time

import numpy as np
import paddle
from tokenizers import Tokenizer


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    parser.add_argument("tensor", type=Path)
    parser.add_argument("tokenizer", type=Path)
    parser.add_argument("report", type=Path)
    args = parser.parse_args()
    tensor = np.load(args.tensor)
    config = paddle.inference.Config(
        str(args.bundle / "inference.json"), str(args.bundle / "inference.pdiparams"),
    )
    config.disable_gpu()
    config.disable_onednn()
    config.set_cpu_math_library_num_threads(2)
    config.switch_ir_optim(False)
    start = time.perf_counter()
    session = paddle.inference.create_predictor(config)
    load_ms = (time.perf_counter() - start) * 1000
    name, = session.get_input_names()
    input_handle = session.get_input_handle(name)
    input_handle.reshape(tensor.shape)
    input_handle.copy_from_cpu(tensor)
    tokenizer = Tokenizer.from_file(str(args.tokenizer))
    eos = tokenizer.token_to_id("</s>")
    records = []
    for repeat in range(1, 4):
        start = time.perf_counter()
        session.run()
        duration_ms = (time.perf_counter() - start) * 1000
        for output in session.get_output_names():
            values = session.get_output_handle(output).copy_to_cpu()
            tokens = values.reshape(-1).tolist()
            records.append(dict(
                repeat=repeat, output=output, dtype=str(values.dtype), shape=values.shape,
                tokens=tokens, duration_ms=duration_ms,
                text=tokenizer.decode(tokens[:tokens.index(eos)]) if eos in tokens else None,
            ))
    report = dict(
        paddle=paddle.__version__, input=name, load_ms=load_ms, runs=records,
        tensor_sha256=hashlib.sha256(args.tensor.read_bytes()).hexdigest(),
    )
    with args.report.open("x") as stream:
        json.dump(report, stream, indent=2)


if __name__ == "__main__":
    main()
