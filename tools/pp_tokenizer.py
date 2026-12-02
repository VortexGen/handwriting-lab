#!/usr/bin/env python3
"""Recover the historical PP tokenizer from the pinned Paddle config.json."""
import argparse
import hashlib
import json
from pathlib import Path

from tokenizers import Tokenizer


CONFIG_SHA256 = "ea32742b976ba34711042cac4e46206f114067949448c2bd8dec60a44d3de1fb"
TOKENIZER_SHA256 = "5f25bb5f4f4ebc32b18a600406be5c52329e4e265df56d6c2f2313b507d274d7"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--parity", type=Path)
    args = parser.parse_args()
    config_bytes = args.config.read_bytes()
    if hashlib.sha256(config_bytes).hexdigest() != CONFIG_SHA256:
        parser.error("config.json does not match the pinned Paddle revision")
    config = json.loads(config_bytes)
    raw = config["PostProcess"]["character_dict"]["fast_tokenizer_file"]
    tokenizer_bytes = json.dumps(raw, ensure_ascii=False, separators=(",", ":")).encode()
    if hashlib.sha256(tokenizer_bytes).hexdigest() != TOKENIZER_SHA256:
        raise ValueError("Recovered tokenizer hash does not match the historical manifest")
    with args.output.open("xb") as stream:
        stream.write(tokenizer_bytes)
    if args.parity:
        tokenizer = Tokenizer.from_str(tokenizer_bytes.decode())
        tokenizer.no_padding()
        examples = ["12/3", r"\frac{12}{3}", r"\mathrm{Nm}", "pi × ñ ÷ 2"]
        bos, eos, pad = (tokenizer.token_to_id(token) for token in ("<s>", "</s>", "<pad>"))
        runs = []
        for text in examples:
            ids = tokenizer.encode(text, add_special_tokens=False).ids
            decoded = tokenizer.decode(ids)
            runs.append({"tokens": [bos, *ids, eos, pad], "text": decoded})
        with args.parity.open("x") as stream:
            json.dump({"bos": bos, "eos": eos, "pad": pad, "runs": runs}, stream, indent=2)


if __name__ == "__main__":
    main()
