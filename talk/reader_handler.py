"""Mode lecture : le texte saisi est prononcé tel quel, sans modèle de langage."""
import re
from typing import Dict, Optional

from loguru import logger
from pydantic import BaseModel

from chat_engine.common.handler_base import (HandlerBase, HandlerBaseInfo,
                                             HandlerDataInfo, HandlerDetail)
from chat_engine.contexts.handler_context import HandlerContext
from chat_engine.contexts.session_context import SessionContext
from chat_engine.data_models.chat_data.chat_data_model import ChatData
from chat_engine.data_models.chat_data_type import ChatDataType
from chat_engine.data_models.chat_engine_config_data import (ChatEngineConfigModel,
                                                             HandlerBaseConfigModel)
from chat_engine.data_models.chat_stream_config import ChatStreamConfig
from chat_engine.data_models.runtime_data.data_bundle import (DataBundle,
                                                              DataBundleDefinition,
                                                              DataBundleEntry)


class ReaderConfig(HandlerBaseConfigModel, BaseModel):
    pass


class HandlerReader(HandlerBase):
    def get_handler_info(self) -> HandlerBaseInfo:
        return HandlerBaseInfo(config_model=ReaderConfig)

    def load(self, engine_config: ChatEngineConfigModel,
             handler_config: Optional[BaseModel] = None):
        pass

    def create_context(self, session_context: SessionContext, handler_config=None):
        context = HandlerContext(session_context.session_info.session_id)
        context.text = ""
        return context

    def start_context(self, session_context, handler_context):
        pass

    def get_handler_detail(self, session_context: SessionContext,
                           context: HandlerContext) -> HandlerDetail:
        definition = DataBundleDefinition()
        definition.add_entry(DataBundleEntry.create_text_entry("avatar_text"))
        return HandlerDetail(
            inputs={ChatDataType.HUMAN_TEXT: HandlerDataInfo(type=ChatDataType.HUMAN_TEXT)},
            outputs={ChatDataType.AVATAR_TEXT: HandlerDataInfo(
                type=ChatDataType.AVATAR_TEXT, definition=definition)},
        )

    def handle(self, context: HandlerContext, inputs: ChatData,
               output_definitions: Dict[ChatDataType, HandlerDataInfo]):
        if inputs.type != ChatDataType.HUMAN_TEXT:
            return
        context.text += inputs.data.get_main_data() or ""
        if not inputs.is_last_data:
            return
        text, context.text = " ".join(context.text.split()), ""
        if not text:
            return
        logger.info(f"lecture : {text}")

        definition = output_definitions[ChatDataType.AVATAR_TEXT].definition
        streamer = context.data_submitter.get_streamer(ChatDataType.AVATAR_TEXT)
        streamer.new_stream(sources=[inputs.stream_id], name="reader",
                            config=ChatStreamConfig(cancelable=True))
        # Une phrase à la fois : la voix démarre sans attendre la fin du texte.
        for sentence in re.split(r"(?<=[.!?…])\s+", text):
            output = DataBundle(definition)
            output.set_main_data(sentence + " ")
            streamer.stream_data(output)
        end = DataBundle(definition)
        end.set_main_data("")
        end.add_meta("avatar_text_end", True)
        streamer.stream_data(end, finish_stream=True)

    def destroy_context(self, context: HandlerContext):
        pass
