import sqlite3, json, logging
from datetime import datetime
from threading import Lock

logger = logging.getLogger(__name__)

class AdvancedMemory:
    def __init__(self, db_path="/opt/smartfriend-suite/data/memory.db"):
        self.db_path = db_path
        self._lock = Lock()
        self.init_db()
    
    def _get_connection(self):
        """Get a new SQLite connection with proper settings"""
        try:
            conn = sqlite3.connect(self.db_path, timeout=30.0)
            conn.execute("PRAGMA journal_mode=WAL")
            conn.execute("PRAGMA foreign_keys=ON")
            conn.execute("PRAGMA busy_timeout=5000")
            return conn
        except Exception as e:
            logger.error(f"Database connection failed: {e}")
            raise
    
    def init_db(self):
        """Initialize database tables"""
        with self._lock:
            conn = self._get_connection()
            try:
                # memories table
                conn.execute('''
                    CREATE TABLE IF NOT EXISTS memories (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        key TEXT UNIQUE NOT NULL,
                        value TEXT NOT NULL,
                        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                        updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                    )
                ''')
                
                # conversations table
                conn.execute('''
                    CREATE TABLE IF NOT EXISTS conversations (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        user_id TEXT NOT NULL,
                        message TEXT NOT NULL,
                        response TEXT NOT NULL,
                        timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                    )
                ''')
                
                # indexes for performance
                conn.execute('CREATE INDEX IF NOT EXISTS idx_memories_key ON memories(key)')
                conn.execute('CREATE INDEX IF NOT EXISTS idx_conversations_user ON conversations(user_id)')
                conn.execute('CREATE INDEX IF NOT EXISTS idx_conversations_time ON conversations(timestamp)')
                
                conn.commit()
                logger.info("Database initialized successfully")
                
            except Exception as e:
                logger.error(f"Database initialization failed: {e}")
                conn.rollback()
                raise
            finally:
                conn.close()
    
    def set(self, key, value):
        """Store key-value pair"""
        with self._lock:
            conn = self._get_connection()
            try:
                conn.execute('''
                    INSERT OR REPLACE INTO memories (key, value, updated_at)
                    VALUES (?, ?, ?)
                ''', (key, json.dumps(value), datetime.now().isoformat()))
                conn.commit()
                return True
            except Exception as e:
                logger.error(f"Set operation failed for key {key}: {e}")
                conn.rollback()
                return False
            finally:
                conn.close()
    
    def get(self, key):
        """Retrieve value by key"""
        conn = self._get_connection()
        try:
            cursor = conn.execute('SELECT value FROM memories WHERE key = ?', (key,))
            result = cursor.fetchone()
            return json.loads(result[0]) if result else None
        except Exception as e:
            logger.error(f"Get operation failed for key {key}: {e}")
            return None
        finally:
            conn.close()
    
    def log_conversation(self, user_id, message, response):
        """Log conversation"""
        with self._lock:
            conn = self._get_connection()
            try:
                conn.execute('''
                    INSERT INTO conversations (user_id, message, response)
                    VALUES (?, ?, ?)
                ''', (user_id, message, response))
                conn.commit()
                return True
            except Exception as e:
                logger.error(f"Conversation logging failed: {e}")
                conn.rollback()
                return False
            finally:
                conn.close()
    
    def get_stats(self):
        """Get database statistics"""
        conn = self._get_connection()
        try:
            # Memory count
            cursor = conn.execute('SELECT COUNT(*) FROM memories')
            memory_count = cursor.fetchone()[0]
            
            # Conversation count
            cursor = conn.execute('SELECT COUNT(*) FROM conversations')
            conversation_count = cursor.fetchone()[0]
            
            # Database size
            import os
            db_size = os.path.getsize(self.db_path) if os.path.exists(self.db_path) else 0
            
            return {
                "memories": memory_count,
                "conversations": conversation_count,
                "database_size_bytes": db_size,
                "database_size_human": f"{db_size / 1024 / 1024:.2f} MB" if db_size > 0 else "0 MB",
                "health": "healthy"
            }
        except Exception as e:
            logger.error(f"Stats collection failed: {e}")
            return {"error": str(e), "health": "unhealthy"}
        finally:
            conn.close()

# Global instance with error handling
try:
    memory = AdvancedMemory()
    logger.info("AdvancedMemory initialized successfully")
except Exception as e:
    logger.error(f"AdvancedMemory initialization failed: {e}")
    # Fallback to simple memory if advanced fails
    class FallbackMemory:
        def __init__(self): self._store = {}
        def set(self, k, v): self._store[k] = v; return True
        def get(self, k): return self._store.get(k)
        def log_conversation(self, *args): return True
        def get_stats(self): return {"memories": len(self._store), "conversations": 0, "health": "fallback"}
    memory = FallbackMemory()

    def _get_connection(self):
        """Get database connection - fixed version"""
        try:
            import sqlite3
            conn = sqlite3.connect(self.db_path, timeout=30.0)
            conn.row_factory = sqlite3.Row
            return conn
        except Exception as e:
            logging.error(f"Database connection error: {e}")
            # Fallback to in-memory if file db fails
            return sqlite3.connect(":memory:", timeout=30.0)
