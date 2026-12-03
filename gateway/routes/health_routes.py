from flask import Blueprint, jsonify
from services.auth_service import AuthService
from services.blockchain_service import BlockchainService

health_bp = Blueprint('health', __name__, url_prefix='/health')

auth_service = AuthService()
blockchain_service = BlockchainService()

@health_bp.route('', methods=['GET'])
def health_check():
    return jsonify({
        'status': 'ok',
        'service': 'gateway'
    }), 200

@health_bp.route('/dependencies', methods=['GET'])
def dependencies_health():
    status = {
        'gateway': 'ok',
        'auth': 'unknown',
        'blockchain': 'unknown'
    }
    
    auth_success, _, _ = auth_service.verify_token('test')
    status['auth'] = 'ok' if not auth_success or auth_success else 'unreachable'
    
    blockchain_success, _, _ = blockchain_service.validate_blockchain()
    status['blockchain'] = 'ok' if blockchain_success else 'unreachable'
    
    return jsonify(status), 200
