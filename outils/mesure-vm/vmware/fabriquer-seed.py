#!/usr/bin/env python3
"""Fabrique l'ISO « CIDATA » (NoCloud) qui porte la configuration d'installation automatique du poste.

Usage : fabriquer-seed.py USER_DATA_TEMPLATE HASH_MOT_DE_PASSE SORTIE.iso
Dépendance : pycdlib (pip install pycdlib).
"""
import io
import sys

import pycdlib

modele, empreinte, sortie = sys.argv[1:4]
user_data = open(modele, encoding="utf-8").read().replace("@HASH@", empreinte).encode()
meta_data = b"instance-id: poste-01\nlocal-hostname: poste-01\n"

iso = pycdlib.PyCdlib()
iso.new(interchange_level=3, joliet=3, rock_ridge="1.09", vol_ident="CIDATA")
for nom, iso_nom, contenu in (("user-data", "/USERDATA.;1", user_data), ("meta-data", "/METADATA.;1", meta_data)):
    iso.add_fp(io.BytesIO(contenu), len(contenu), iso_nom, rr_name=nom, joliet_path="/" + nom)
iso.write(sortie)
iso.close()
print("écrit :", sortie)
