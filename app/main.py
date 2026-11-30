import logging
import secrets

from fastapi import Depends, FastAPI, HTTPException, Response
from fastapi.security import APIKeyHeader
from prometheus_client import CONTENT_TYPE_LATEST, generate_latest

from app.analyzer import ServiceMetrics, analyze_health
from app.config import load_settings
from app.metrics import collect_metrics

def create_app() -> FastAPI:
    settings = load_settings()

    logging.basicConfig(level=settings.log_level)
    logger = logging.getLogger(__name__)

    app = FastAPI(
        title="Service Health Analyzer",
        version=settings.version,
    )

    app.middleware("http")(collect_metrics)


    api_key_header = APIKeyHeader(
        name="X-API-Key",
        auto_error=False,
    )

    def authenticate(api_key: str | None = Depends(api_key_header)):
        if api_key is None or not secrets.compare_digest(
            api_key.encode(),
            settings.api_key.get_secret_value().encode(),
        ):
            raise HTTPException(
                status_code=401,
                detail="Invalid or missing API key",
                headers={"WWW-Authenticate": "APIKey"},
            )


    @app.get("/")
    def home():
        return {
            "service": settings.app_name,
            "version": settings.version,
            "enviroment": settings.app_env,
        }
    
    
    @app.get("/health")
    def health():
        return {"status": "healthy"}


    @app.get("/metrics")
    def metrics():
        return Response(
            content=generate_latest(),
            headers={"Content-Type": CONTENT_TYPE_LATEST},
        )


    @app.post("/analyze", dependencies=[Depends(authenticate)])
    def analyze(data: ServiceMetrics):
        result = analyze_health(data, settings)

        logger.info(
            "Analysis completed with status: %s",
            result["status"],
        )

        return result

    return app