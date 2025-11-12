import logging, os, sys
from logging.handlers import RotatingFileHandler
def setup_logging():
    log_dir = os.getenv("LOG_DIR", "/opt/smartfrind/logs")
    os.makedirs(log_dir, exist_ok=True)
    log_file = os.path.join(log_dir, "smartfrind.log")
    root = logging.getLogger()
    root.setLevel(logging.INFO)
    fmt = logging.Formatter("%(asctime)s [%(levelname)s] %(name)s: %(message)s")
    ch = logging.StreamHandler(sys.stdout); ch.setFormatter(fmt); root.addHandler(ch)
    fh = RotatingFileHandler(log_file, maxBytes=5*1024*1024, backupCount=5, encoding="utf-8")
    fh.setFormatter(fmt); root.addHandler(fh)
