"""API routes for MyGarage."""

from app.routes.address_book import router as address_book_router
from app.routes.attachments import router as attachments_router
from app.routes.backup import router as backup_router
from app.routes.country_profiles import router as country_profiles_router
from app.routes.dashboard import router as dashboard_router
from app.routes.fuel import router as fuel_router
from app.routes.fuel_prices import address_book_fuel_prices_router, fuel_prices_router
from app.routes.maintenance import rules_router as maintenance_rules_router
from app.routes.maintenance import types_router as maintenance_types_router
from app.routes.notifications import router as notifications_router
from app.routes.odometer import router as odometer_router
from app.routes.photos import router as photos_router
from app.routes.recall import recalls_router
from app.routes.reminders import packs_router as reminder_packs_router
from app.routes.reminders import router as reminders_router
from app.routes.service_visits import router as service_visits_router
from app.routes.settings import router as settings_router
from app.routes.supplies import router as supplies_router
from app.routes.supplies import vehicle_supplies_router
from app.routes.vehicles import router as vehicles_router
from app.routes.vendors import router as vendors_router
from app.routes.warranty import router as warranty_router

__all__ = [
    "vehicles_router",
    "photos_router",
    "fuel_router",
    "odometer_router",
    "dashboard_router",
    "warranty_router",
    "recalls_router",
    "fuel_prices_router",
    "address_book_fuel_prices_router",
    "settings_router",
    "backup_router",
    "attachments_router",
    "address_book_router",
    "notifications_router",
    "vendors_router",
    "reminders_router",
    "maintenance_rules_router",
    "maintenance_types_router",
    "reminder_packs_router",
    "country_profiles_router",
    "service_visits_router",
    "supplies_router",
    "vehicle_supplies_router",
]
