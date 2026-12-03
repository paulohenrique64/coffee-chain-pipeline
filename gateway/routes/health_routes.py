import requests
from flask import Blueprint, jsonify
from config import Config

health_bp = Blueprint('health', __name__, url_prefix='/health')

DEPENDENCIES = {
    'auth': lambda: f"{Config.AUTH_API_URL}/auth/public-key",
    'blockchain': lambda: f"{Config.BLOCKCHAIN_API_URL}/health",
}


def _check(url: str) -> str:
    try:
        response = requests.get(url, timeout=3)
        return 'ok' if response.status_code == 200 else 'unreachable'
    except requests.exceptions.RequestException:
        return 'unreachable'


@health_bp.route('', methods=['GET'])
def health_check():
    return jsonify({
        'status': 'ok',
        'service': 'gateway'
    }), 200


@health_bp.route('/dependencies', methods=['GET'])
def dependencies_health():
    status = {'gateway': 'ok'}
    for name, url in DEPENDENCIES.items():
        status[name] = _check(url())

    healthy = all(value == 'ok' for value in status.values())
    return jsonify(status), 200 if healthy else 503
