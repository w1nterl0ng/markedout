import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent/'src'))
from marked import main
try:
    main()
except Exception as error:
    print(error)
    sys.exit(1)
