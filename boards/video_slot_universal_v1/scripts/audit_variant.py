# SPDX-FileCopyrightText: 2027 Isevision project
# SPDX-License-Identifier: MIT
# See the LICENSE file in the board project root.

from pathlib import Path
import runpy
runpy.run_path(str(Path(__file__).with_name('audit_j2.py')),run_name='__main__')
