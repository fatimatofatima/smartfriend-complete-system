from reverse_text import Input, run, Output

def test_run_basic():
    out = run(Input(text="hello"))
    assert out == Output(text="olleh")

def test_run_arabic():
    out = run(Input(text="مرحبا"))
    assert out == Output(text="ابحرم")
