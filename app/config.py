import os
from typing import Literal
from dotenv import load_dotenv

from pydantic import BaseModel, Field, SecretStr 

class Settings(BaseModel):   # define the class variable with pydantic 
    app_name: str
    app_env: str
    version: str
    log_level: Literal["DEBUG", "INFO", "WARNING", "ERROR", "CREITICAL"]

    cpu_threshold: float = Field(ge=0, le=100)
    memory_threshold: float = Field(ge=0, le=100)
    latency_threshold_ms: float = Field(ge=0, allow_inf_nan=False)
    error_rate_threshold: float = Field(ge=0, le=100)


    api_key: SecretStr

def load_settings() -> Settings:   # func to load the configuration 
    load_dotenv(override=False)
    api_key = os.getenv("API_KEY")

    if not api_key or not api_key.strip():
        raise RuntimeError("API_KEY enviroment variable is required")

    return Settings.model_validate({
        "app_name": os.getenv("APP_NAME", "service-health-analyzer"),
        "app_env": os.getenv("APP_ENV", "development"),
        "version": os.getenv("VERSION", "v1"),
        "log_level": os.getenv("LOG_LEVEL", "INFO").upper(),
        "cpu_threshold": os.getenv("CPU_THRESHOLD", "80"),
        "memory_threshold": os.getenv("MEMORY_THRESHOLD", "85"),
        "latency_threshold_ms": os.getenv("LATENCY_THRESHOLD_MS", "300"),
        "error_rate_threshold": os.getenv("ERROR_RATE_THRESHOLD", "5"),
        "api_key": api_key,
    })