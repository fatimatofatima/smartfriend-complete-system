from skill_template import Input, run, Output

def test_run_basic():
    out = run(Input(text="ok"))
    assert out == Output(text="OK")

def test_run_arabic():
    out = run(Input(text="مرحبا"))
    assert out == Output(text="مرحبا".upper())
