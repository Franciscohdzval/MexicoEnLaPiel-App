import pathlib, urllib.request, hashlib, tarfile, time, os, tempfile
base="https://raw.githubusercontent.com/Franciscohdzval/MexicoEnLaPiel-App/f1b450b5f1a91f117a90cf3f624b11240b95d066/"
files={"backend/server.py":"0aafad9ea0e1cfea8b4268685162f3e5ade1f2b29b31c240ce3aefb0ca263a21","backend/schema.sql":"1fd5e95fd27e6b9192f47d7ee542cdbe11c142caa97960041960a56d129501e9","backend/admin.py":"e876b1142d7f6fe1837d21865bba0d22ef9e723d0a8c77a43586dd68edc22408","backend/alwaysdata_moderator.py":"831cb5dfb07665437192ee568bd900006711effa0bfab43a252b1a724cc738ba"}
assert pathlib.Path("alwaysdata_wsgi.py").is_file()
data={}
for name, sha in files.items():
 with urllib.request.urlopen(base+name,timeout=30) as r: content=r.read()
 assert hashlib.sha256(content).hexdigest()==sha, name
 data[name]=content
backup=pathlib.Path.home()/("mexico-moderation-backup-"+str(int(time.time()))+".tar.gz")
with tarfile.open(backup,"x:gz") as t:
 for name in files:
  if pathlib.Path(name).exists(): t.add(name)
for name, content in data.items():
 p=pathlib.Path(name)
 with tempfile.NamedTemporaryFile(dir=p.parent,delete=False) as f:
  f.write(content)
 os.chmod(f.name,0o644)
 os.replace(f.name,p)
print("API actualizada. Respaldo:",backup)
