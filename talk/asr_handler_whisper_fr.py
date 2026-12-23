"""Reconnaissance vocale en français (Whisper) pour OpenAvatarChat.

Reprend l'interface du module asr/sensevoice, qui ne couvre pas le français.
"""
from typing import Dict, Optional, cast

import numpy as np
import torch
from loguru import logger
from pydantic import BaseModel, Field
from transformers import pipeline

from chat_engine.common.handler_base import (HandlerBase, HandlerBaseInfo,
                                             HandlerDataInfo, HandlerDetail)
from chat_engine.contexts.handler_context import HandlerContext
from chat_engine.contexts.session_context import SessionContext
from chat_engine.data_models.chat_data.chat_data_model import ChatData
from chat_engine.data_models.chat_data_type import ChatDataType
from chat_engine.data_models.chat_engine_config_data import (ChatEngineConfigModel,
                                                             HandlerBaseConfigModel)
from chat_engine.data_models.runtime_data.data_bundle import (DataBundle,
                                                              DataBundleDefinition,
                                                              DataBundleEntry)


class WhisperConfig(HandlerBaseConfigModel, BaseModel):
    model_name: str = Field(default="openai/whisper-small")
    language: str = Field(default="french")


class WhisperContext(HandlerContext):
    def __init__(self, session_id: str):
        super().__init__(session_id)
        self.clips = []


class HandlerWhisperFR(HandlerBase):
    def __init__(self):
        super().__init__()
        self.pipe = None
        self.language = "french"

    def get_handler_info(self) -> HandlerBaseInfo:
        return HandlerBaseInfo(name="ASR_Whisper_FR", config_model=WhisperConfig)

    def load(self, engine_config: ChatEngineConfigModel,
             handler_config: Optional[BaseModel] = None):
        config = handler_config if isinstance(handler_config, WhisperConfig) else WhisperConfig()
        self.language = config.language
        cuda = torch.cuda.is_available()
        logger.info(f"load model {config.model_name}")
        self.pipe = pipeline("automatic-speech-recognition", model=config.model_name,
                             device="cuda:0" if cuda else "cpu",
                             torch_dtype=torch.float16 if cuda else torch.float32)

    def create_context(self, session_context: SessionContext, handler_config=None):
        return WhisperContext(session_context.session_info.session_id)

    def start_context(self, session_context, handler_context):
        pass

    def get_handler_detail(self, session_context: SessionContext,
                           context: HandlerContext) -> HandlerDetail:
        definition = DataBundleDefinition()
        definition.add_entry(DataBundleEntry.create_audio_entry("avatar_audio", 1, 24000))
        return HandlerDetail(
            inputs={ChatDataType.HUMAN_AUDIO: HandlerDataInfo(type=ChatDataType.HUMAN_AUDIO)},
            outputs={ChatDataType.HUMAN_TEXT: HandlerDataInfo(type=ChatDataType.HUMAN_TEXT,
                                                              definition=definition)},
        )

    def handle(self, context: HandlerContext, inputs: ChatData,
               output_definitions: Dict[ChatDataType, HandlerDataInfo]):
        if inputs.type != ChatDataType.HUMAN_AUDIO:
            return
        context = cast(WhisperContext, context)
        audio = inputs.data.get_main_data()
        if audio is not None:
            clip = np.asarray(audio).reshape(-1)
            if clip.dtype == np.int16:
                clip = clip.astype(np.float32) / 32768
            context.clips.append(clip.astype(np.float32))
        if not inputs.is_last_data or not context.clips:
            return

        speech = np.concatenate(context.clips)
        context.clips = []
        result = self.pipe({"raw": speech, "sampling_rate": 16000}, chunk_length_s=30,
                           generate_kwargs={"language": self.language, "task": "transcribe"})
        text = result["text"].strip()
        if not text:
            return
        logger.info(f"transcription: {text}")
        output = DataBundle(output_definitions[ChatDataType.HUMAN_TEXT].definition)
        output.set_main_data(text)
        context.submit_data(output, finish_stream=True)

    def destroy_context(self, context: HandlerContext):
        pass
