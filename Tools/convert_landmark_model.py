"""Export the shared GLDv2 mobile descriptor from Google's landmarks V1 Lite model.

Usage: python convert_landmark_model.py asia/1.tflite App/Model/landmark_encoder.mlpackage
Requires coremltools, numpy and tflite. Only used when building model assets.
"""
import sys
from pathlib import Path

import coremltools as ct
import numpy as np
import tflite
from coremltools.converters.mil import Builder as mb


def convert(source, destination):
    graph_model = tflite.Model.GetRootAsModel(Path(source).read_bytes(), 0)
    graph = graph_model.Subgraphs(0)
    names = {v: k for k, v in vars(tflite.BuiltinOperator).items() if isinstance(v, int)}

    def weights(index):
        tensor = graph.Tensors(index)
        assert tensor.Type() == tflite.TensorType.FLOAT32
        return graph_model.Buffers(tensor.Buffer()).DataAsNumpy().view('<f4').reshape(tensor.ShapeAsNumpy())

    def options(op, cls):
        table = op.BuiltinOptions()
        opt = cls()
        opt.Init(table.Bytes, table.Pos)
        return opt

    @mb.program(input_specs=[mb.TensorSpec(shape=(1, 3, 321, 321))], opset_version=ct.target.iOS17)
    def encoder(image):
        # The Lite graph's first four ops scale RGB bytes to [-1, 1].
        values = {148: mb.add(x=mb.mul(x=image, y=2.0 / 255.0), y=-1.0)}
        for i in range(4, 135):
            op = graph.Operators(i)
            kind = names[graph_model.OperatorCodes(op.OpcodeIndex()).BuiltinCode()]
            inputs = list(op.InputsAsNumpy())
            x = values[inputs[0]]
            activation = tflite.ActivationFunctionType.NONE
            if kind in ('CONV_2D', 'DEPTHWISE_CONV_2D'):
                depthwise = kind == 'DEPTHWISE_CONV_2D'
                opt = options(op, tflite.DepthwiseConv2DOptions if depthwise else tflite.Conv2DOptions)
                weight = weights(inputs[1]).transpose((3, 0, 1, 2) if depthwise else (0, 3, 1, 2))
                y = mb.conv(x=x, weight=weight, bias=weights(inputs[2]), groups=weight.shape[0] if depthwise else 1,
                            pad_type='same' if opt.Padding() == tflite.Padding.SAME else 'valid',
                            strides=[opt.StrideH(), opt.StrideW()])
                activation = opt.FusedActivationFunction()
            elif kind == 'HARD_SWISH':
                y = mb.mul(x=x, y=mb.sigmoid_hard(x=x, alpha=1.0/6.0, beta=0.5))
            elif kind in ('ADD', 'MUL', 'MAXIMUM', 'POW'):
                other = values[inputs[1]] if inputs[1] in values else weights(inputs[1])
                y = {'ADD': mb.add, 'MUL': mb.mul, 'MAXIMUM': mb.maximum, 'POW': mb.pow}[kind](x=x, y=other)
                if kind in ('ADD', 'MUL'):
                    activation = options(op, tflite.AddOptions if kind == 'ADD' else tflite.MulOptions).FusedActivationFunction()
            elif kind in ('AVERAGE_POOL_2D', 'MEAN'):
                # Every pool in this fixed 321x321 backbone spans the spatial dimensions.
                y = mb.reduce_mean(x=x, axes=[2, 3], keep_dims=True)
            else:
                raise ValueError(kind)
            if activation == tflite.ActivationFunctionType.RELU:
                y = mb.relu(x=y)
            elif activation == tflite.ActivationFunctionType.RELU6:
                y = mb.clip(x=y, alpha=0.0, beta=6.0)
            elif activation != tflite.ActivationFunctionType.NONE:
                raise ValueError(activation)
            values[op.Outputs(0)] = y

        # Ops 135–147 reshape, project and batch-normalize. The caller L2-normalizes
        # this vector in float32, avoiding half-precision errors on the normalization.
        vector = mb.reshape(x=values[279], shape=(1, 1280))
        projection = mb.linear(x=vector, weight=weights(45))
        return mb.add(x=mb.mul(x=projection, y=weights(44)), y=weights(43), name='descriptor')

    model = ct.convert(encoder, inputs=[ct.ImageType(name='image', shape=(1, 3, 321, 321))],
                       minimum_deployment_target=ct.target.iOS17, compute_precision=ct.precision.FLOAT32)
    model.author = 'Google (original weights); WAiNK (Core ML conversion)'
    model.license = 'Apache-2.0'
    model.short_description = '64-dimensional Google Landmarks V1 retrieval descriptor'
    model.save(destination)


if __name__ == '__main__':
    convert(*sys.argv[1:])
