#!/usr/bin/env python3
"""Reproduce the audited Ink Formula Lab shape metadata from its raw ONNX."""
import argparse
import hashlib
from pathlib import Path

import onnx


RAW_SHA256 = "6d24333f86478d765fe6fa6fc3bd8061c52044433aafda18399f49cde3fe4d6a"
HISTORICAL_SHA256 = "b44b1112caaa45609cc1b2abdb495b976e846cf20ec65306ccbb64a05bf7b18d"
# Verified against Ink Formula Lab 6c53480 scripts/fix_pp_shapes.py.
VECTOR_VALUES = {
    "p2o.yield.5", "p2o.sub_block.pd_op.if.3.0", "p2o.pd_op.full.17.0",
    "p2o.pd_op.while.0.3", "p2o.sub_block.pd_op.scale.16.0",
}


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def subgraphs(graph):
    yield graph
    for node in graph.node:
        for attribute in node.attribute:
            if attribute.type == onnx.AttributeProto.GRAPH:
                yield from subgraphs(attribute.g)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if digest(args.source) != RAW_SHA256:
        parser.error("source hash does not match the audited raw export")
    if args.output.exists():
        parser.error("output already exists")
    model = onnx.load(args.source)
    for graph in subgraphs(model.graph):
        for value in (*graph.input, *graph.output, *graph.value_info):
            if value.name in VECTOR_VALUES and not value.type.tensor_type.shape.dim:
                value.type.tensor_type.shape.dim.add().dim_value = 1
    staging = args.output.with_suffix(".staged.onnx")
    with staging.open("xb") as stream:
        stream.write(model.SerializeToString())
    if digest(staging) != HISTORICAL_SHA256:
        raise ValueError(f"unexpected historical graph hash: {digest(staging)}")
    staging.rename(args.output)
    print(HISTORICAL_SHA256)


if __name__ == "__main__":
    main()
