import os, types, datetime
os.environ["JWT_SECRET"] = "secret-de-test-assez-long-pour-hs256-0123456789"
src = open("/app/app.py").read().replace("\ninit_db()\n", "\n")
A = types.ModuleType("A")
exec(compile(src, "app.py", "exec"), A.__dict__)
import bcrypt, jwt, pytest

def test_valid_ok():
    assert A.valid("khadija", "Motdepasse123")

@pytest.mark.parametrize("u,p", [
    ("ab", "Motdepasse123"),
    ("admin' OR 1=1--", "Motdepasse123"),
    ("khadija", "court"),
    ("khadija", "x" * 73),
    (None, "Motdepasse123"),
    ("khadija", 12345678),
])
def test_valid_rejette(u, p):
    assert not A.valid(u, p)

def test_bcrypt():
    h1 = bcrypt.hashpw(b"Motdepasse123", bcrypt.gensalt())
    h2 = bcrypt.hashpw(b"Motdepasse123", bcrypt.gensalt())
    assert h1 != h2
    assert bcrypt.checkpw(b"Motdepasse123", h1)
    assert not bcrypt.checkpw(b"autre", h1)

def test_jwt_expire_refuse():
    exp = datetime.datetime.utcnow() - datetime.timedelta(seconds=5)
    t = jwt.encode({"sub": "x", "exp": exp}, A.secret("JWT_SECRET"), algorithm="HS256")
    with pytest.raises(jwt.ExpiredSignatureError):
        jwt.decode(t, A.secret("JWT_SECRET"), algorithms=["HS256"])

def test_jwt_alg_none_refuse():
    t = jwt.encode({"sub": "x"}, key=None, algorithm="none")
    with pytest.raises(jwt.PyJWTError):
        jwt.decode(t, A.secret("JWT_SECRET"), algorithms=["HS256"])

def test_jwt_mauvaise_signature():
    t = jwt.encode({"sub": "x"}, "autre-secret-0123456789-0123456789-xx", algorithm="HS256")
    with pytest.raises(jwt.InvalidSignatureError):
        jwt.decode(t, A.secret("JWT_SECRET"), algorithms=["HS256"])
