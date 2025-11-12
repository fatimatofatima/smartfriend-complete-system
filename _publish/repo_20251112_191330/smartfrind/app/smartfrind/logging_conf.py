import logging, os, sys
from logging.handlers import RotatingFileHandler
def setup_logging():
    level = os.getenv("LOG_LEVEL", "INFO").upper()
    fmt = os.getenv("LOG_FORMAT", "%(asctime)s %(levelname)s [%(name)s] %(message)s")
    root = logging.getLogger(); root.setLevel(level)
    for h in list(root.handlers): root.removeHandler(h)
    sh = logging.StreamHandler(sys.stdout); sh.setFormatter(logging.Formatter(fmt)); root.addHandler(sh)
    log_file = os.getenv("LOG_FILE")
    if log_file:
        try:
            os.makedirs(os.path.dirname(log_file), exist_ok=True)
            fh = RotatingFileHandler(log_file, maxBytes=int(os.getenv("LOG_MAX_BYTES", str(5*1024*1024))), backupCount=int(os.getenv("LOG_BACKUPS","5")), encoding="utf-8")
            fh.setFormatter(logging.Formatter(fmt)); root.addHandler(fh); root.info("file logging: %s", log_file)
        except Exception as e:
            root.warning("file logging disabled: %s", e)
