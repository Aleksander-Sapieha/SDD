#
#   file: SDD/PYSDD/loader.py
#   
#   Creator: Aleksander Sapieha (sourceguy68@gmail.com)
#
#   Contributors:
#   Aleksander Sapieha (sourceguy68@gmail.com)
#

import os

from PYSDD.parser import Parser
from PYSDD.errors import SDDFileError

def loads(source):
    """Parse SDD source text."""
    return Parser(source).parse()


def load(filepath):
    """Load and parse an SDD file."""
    if not os.fsdecode(filepath).lower().endswith(".sdd"):
        raise SDDFileError("Please use a .sdd file extension")

    with open(filepath, "r", encoding="utf-8") as file:
        source = file.read()

    return loads(source)
