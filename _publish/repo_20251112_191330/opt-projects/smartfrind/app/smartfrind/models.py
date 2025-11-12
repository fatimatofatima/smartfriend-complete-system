from sqlalchemy import Column, Integer, String, Text, DateTime, Float, Index
from sqlalchemy.sql import func
from .db import Base
class KnowledgeBase(Base):
    __tablename__ = "knowledge_base"
    id = Column(Integer, primary_key=True)
    title = Column(String(255))
    raw_data = Column(Text, nullable=False)
    category = Column(String(64), nullable=False, default="general")
    tags = Column(String(512))
    source_link = Column(String(512))
    importance = Column(Float, default=0.0)
    created_at = Column(DateTime, server_default=func.now())
    __table_args__ = (Index("ix_kb_created", created_at.desc()),)
class SemanticIndex(Base):
    __tablename__ = "semantic_index"
    id = Column(Integer, primary_key=True)
    item_type = Column(String(32))  # kb|memory
    item_id = Column(Integer, nullable=False)
    vector = Column(Text)  # placeholder for serialized embeddings or external id
    created_at = Column(DateTime, server_default=func.now())
class UserLongTermMemory(Base):
    __tablename__ = "user_long_term_memory"
    id = Column(Integer, primary_key=True)
    user_id = Column(String(128), index=True)
    content = Column(Text, nullable=False)
    summary = Column(Text)
    tags = Column(String(512))
    importance = Column(Float, default=0.0)
    created_at = Column(DateTime, server_default=func.now())
    __table_args__ = (Index("ix_mem_user_created", user_id, created_at.desc()),)
