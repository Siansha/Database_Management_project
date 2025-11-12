# config.py
import os
from dotenv import load_dotenv

# Load environment variables from .env file
load_dotenv()

class Config:
    # Flask settings
    SECRET_KEY = os.environ.get('SECRET_KEY', 'default-insecure-key')
    
    # Database configuration (MySQL Connector)
    DB_HOST = os.environ.get('DB_HOST', 'localhost')
    DB_USER = os.environ.get('DB_USER', 'root')
    DB_PASSWORD = os.environ.get('DB_PASSWORD', 'password')
    DB_DATABASE = os.environ.get('DB_DATABASE', 'mini_project')
    
    # OpenAI API Key for Natural Language Query Module
    COHERE_API_KEY = os.environ.get('COHERE_API_KEY')
    
    # CSRF Protection
    WTF_CSRF_ENABLED = True
    
    # Set up basic logging configuration
    LOG_LEVEL = os.environ.get('LOG_LEVEL', 'INFO')

    @staticmethod
    def init_app(app):
        # Additional configuration steps can go here
        pass